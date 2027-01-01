extends Control
## 2D-локация «Хаб-лобби» INFINITE TOWER (этап 36): ночной лагерь гильдии у
## подножия Башни — оригинальная сцена с интерактивными точками (Круг
## Призыва, таверна, лавка торговца, шатёр отряда, доска заказов, Врата
## Башни) и героями, которые живут в жилых точках.
##
## Слой: Presentation. Не содержит игровых правил и не обращается к сессии,
## сохранениям или файлам: получает готовое представление хаба от контроллера
## через `GameView`. Пользовательский выбор точки сообщается сигналом
## `location_selected`; отрисовка и hit-testing детерминированы (никаких
## случайных чисел и системных часов).
##
## Вся графика оригинальная процедурная (`ProceduralArt` + `AssetLibrary`):
## фон `hub_background` 960×360, иконки точек `hub_*`, спрайты героев из
## боевого набора. Ассеты, имена и образы сторонних игр не используются.

const AssetLibrary = preload("res://scripts/presentation/ui/asset_library.gd")

signal location_selected(location_id: String)

const MAX_LOCATIONS := 16
const MAX_VISIBLE_RESIDENTS := 4
const MAX_VISIBLE_CITIZENS := 6
const CITIZEN_ASSIGNED_ALPHA := 1.0
const CITIZEN_IDLE_ALPHA := 0.78
const IDLE_BOB_AMPLITUDE := 1.4
const IDLE_SPEED := 2.2
const DEFAULT_BACKGROUND_COLOR := Color("0b1220")
const COLOR_ACCENT := Color("7ed8e8")
const COLOR_GOLD := Color("f2c46d")
const COLOR_TEXT := Color("e6eefc")
const COLOR_MUTED := Color("8ea2c8")
const COLOR_LOCKED := Color("6b7794")
const COLOR_DARK := Color("0b1220")
const LABEL_HEIGHT := 16.0

var assets: AssetLibrary

var _locations: Array[Dictionary] = []
var _selected_id := ""
var _sprites: Dictionary = {}
var _idle_enabled := true
var _idle_time := 0.0

func _init() -> void:
	assets = AssetLibrary.new()
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	clip_contents = true
	focus_mode = Control.FOCUS_NONE
	set_process(false)

func set_assets(library: AssetLibrary) -> void:
	if library == null:
		return
	assets = library
	_sprites.clear()
	queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()

## Лёгкие idle-эффекты жителей (покачивание спрайтов у зданий): время
## накапливается только при включённой анимации и наличии обывателей в хабе.
## Детерминировано: смещение зависит от времени и стабильного хеша id жителя.
func _process(delta: float) -> void:
	if not _idle_enabled:
		return
	if not _has_citizens():
		return
	# Скрытый оверлей хаба не тратит кадры на idle-анимацию.
	if not is_inside_tree() or not is_visible_in_tree():
		return
	advance_idle(delta)

## Продвигает время idle-анимации на `delta` секунд и перерисовывает сцену
## (используется `_process` и тестами).
func advance_idle(delta: float) -> void:
	var step := maxf(0.0, delta)
	if step <= 0.0:
		return
	_idle_time += step
	queue_redraw()

func set_idle_animation_enabled(enabled: bool) -> void:
	_idle_enabled = enabled
	set_process(enabled and _has_citizens())

func idle_time() -> float:
	return _idle_time

func _has_citizens() -> bool:
	for location in _locations:
		if not (location.get("citizens", []) as Array).is_empty():
			return true
	return false

# --- Публичный контракт -----------------------------------------------------

## Устанавливает готовое представление хаба от контроллера:
## `{hub, locations:[{id,name,icon,action,description,anchor_x,anchor_y,
## heroes_reside,visited,residents:[{id,name,class,rarity}]}], ...}`.
## Некорректные записи отбрасываются, дубли id игнорируются, порядок
## сохраняется. Если выбранная точка исчезла — выбор сбрасывается.
func set_hub_view(view: Dictionary) -> void:
	var normalized: Array[Dictionary] = []
	var seen_ids := {}
	var raw_locations: Variant = view.get("locations", [])
	if typeof(raw_locations) == TYPE_ARRAY:
		for raw_location in (raw_locations as Array):
			if normalized.size() >= MAX_LOCATIONS:
				break
			if typeof(raw_location) != TYPE_DICTIONARY:
				continue
			var location: Dictionary = raw_location
			var location_id := String(location.get("id", "")).strip_edges()
			if location_id.is_empty() or seen_ids.has(location_id):
				continue
			seen_ids[location_id] = true
			var residents: Array = []
			var raw_residents: Variant = location.get("residents", [])
			if typeof(raw_residents) == TYPE_ARRAY:
				for raw_resident in (raw_residents as Array):
					if typeof(raw_resident) != TYPE_DICTIONARY:
						continue
					var resident: Dictionary = raw_resident
					var resident_id := String(resident.get("id", "")).strip_edges()
					if resident_id.is_empty():
						continue
					residents.append({
						"id": resident_id,
						"name": String(resident.get("name", "")).strip_edges(),
						"class": String(resident.get("class", "")).strip_edges(),
						"rarity": String(resident.get("rarity", "")).strip_edges()
					})
			var citizens: Array = []
			var raw_citizens: Variant = location.get("citizens", [])
			if typeof(raw_citizens) == TYPE_ARRAY:
				for raw_citizen in (raw_citizens as Array):
					if typeof(raw_citizen) != TYPE_DICTIONARY:
						continue
					var citizen: Dictionary = raw_citizen
					var citizen_id := String(citizen.get("id", "")).strip_edges()
					if citizen_id.is_empty():
						continue
					citizens.append({
						"id": citizen_id,
						"name": String(citizen.get("name", "")).strip_edges(),
						"profession_id": String(citizen.get("profession_id", "")).strip_edges(),
						"profession_name": String(citizen.get("profession_name", "")).strip_edges(),
						"rarity": String(citizen.get("rarity", "N")).strip_edges(),
						"mastery_level": String(citizen.get("mastery_level", "apprentice")).strip_edges(),
						"assigned": bool(citizen.get("assigned", false))
					})
			normalized.append({
				"id": location_id,
				"name": String(location.get("name", "")).strip_edges(),
				"icon": String(location.get("icon", "")).strip_edges(),
				"action": String(location.get("action", "none")).strip_edges(),
				"description": String(location.get("description", "")).strip_edges(),
				"anchor_x": clampf(_safe_float(location.get("anchor_x", 0.5), 0.5), 0.0, 1.0),
				"anchor_y": clampf(_safe_float(location.get("anchor_y", 0.5), 0.5), 0.0, 1.0),
				"heroes_reside": bool(location.get("heroes_reside", false)),
				"visited": bool(location.get("visited", false)),
				"locked": bool(location.get("locked", false)),
				"locked_hint": String(location.get("locked_hint", "")).strip_edges(),
				"residents": residents,
				"work_slots": maxi(0, int(_safe_float(location.get("work_slots", 0), 0.0))),
				"profession_id": String(location.get("profession_id", "")).strip_edges(),
				"assigned_count": maxi(0, int(_safe_float(location.get("assigned_count", 0), 0.0))),
				"citizens": citizens
			})
	_locations = normalized
	_sprites.clear()
	if not _has_location(_selected_id):
		_selected_id = ""
	set_process(_idle_enabled and _has_citizens())
	queue_redraw()

## Выбранная (подсвеченная) точка; пустая строка снимает выбор.
func set_selected(location_id: String) -> void:
	var normalized := location_id.strip_edges()
	if not normalized.is_empty() and not _has_location(normalized):
		normalized = ""
	if normalized == _selected_id:
		return
	_selected_id = normalized
	queue_redraw()

func selected_location_id() -> String:
	return _selected_id

func locations() -> Array[Dictionary]:
	return _locations.duplicate(true)

func has_locations() -> bool:
	return not _locations.is_empty()

## Rect точки (круг hit-зоны) в локальных координатах; пустой Rect2, если
## точки нет или размер контрола ещё не задан.
func marker_rect(location_id: String) -> Rect2:
	var id := location_id.strip_edges()
	if id.is_empty() or size.x <= 1.0 or size.y <= 1.0:
		return Rect2()
	var markers := layout_markers(Rect2(Vector2.ZERO, size), _locations)
	if not markers.has(id):
		return Rect2()
	var marker: Dictionary = markers[id]
	var center: Vector2 = marker["center"]
	var hit := float(marker["hit_radius"])
	return Rect2(center - Vector2(hit, hit), Vector2(hit * 2.0, hit * 2.0))

## Программный выбор точки по координате (используется `_gui_input` и
## тестами): возвращает id выбранной точки или "" и испускает
## `location_selected` при попадании.
func select_at(point: Vector2) -> String:
	if size.x <= 1.0 or size.y <= 1.0:
		return ""
	var id := marker_at(Rect2(Vector2.ZERO, size), _locations, point)
	if id.is_empty():
		return ""
	location_selected.emit(id)
	return id

# --- Чистые функции раскладки (тестируемые без сцены) -----------------------

## Визуальный радиус маркера точки в прямоугольнике сцены.
static func marker_radius(rect: Rect2) -> float:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return 0.0
	return clampf(minf(rect.size.x, rect.size.y) * 0.085, 18.0, 30.0)

## Радиус зоны попадания (touch-цель ≥ 56 px в диаметре: видимый радиус + 10).
static func hit_radius(rect: Rect2) -> float:
	var radius := marker_radius(rect)
	if radius <= 0.0:
		return 0.0
	return radius + 10.0

## Раскладка маркеров точек: `{id: {center, radius, hit_radius, label_rect}}`.
## Якоря 0..1 раскладываются внутри прямоугольника с отступами под hit-зону
## и подпись, поэтому маркеры и подписи не выходят за границы сцены.
static func layout_markers(rect: Rect2, locations: Array) -> Dictionary:
	var result := {}
	if rect.size.x <= 1.0 or rect.size.y <= 1.0:
		return result
	var radius := marker_radius(rect)
	var hit := hit_radius(rect)
	var pad := hit + 6.0
	var usable_w := maxf(1.0, rect.size.x - pad * 2.0)
	var usable_h := maxf(1.0, rect.size.y - pad * 2.0)
	for raw_location in locations:
		if typeof(raw_location) != TYPE_DICTIONARY:
			continue
		var location: Dictionary = raw_location
		var location_id := String(location.get("id", "")).strip_edges()
		if location_id.is_empty() or result.has(location_id):
			continue
		var ax := clampf(_safe_float(location.get("anchor_x", 0.5), 0.5), 0.0, 1.0)
		var ay := clampf(_safe_float(location.get("anchor_y", 0.5), 0.5), 0.0, 1.0)
		var center := Vector2(
			rect.position.x + pad + ax * usable_w,
			rect.position.y + pad + ay * usable_h
		)
		result[location_id] = {
			"center": center,
			"radius": radius,
			"hit_radius": hit,
			"label_rect": _label_rect(rect, center, radius)
		}
	return result

## Точка под координатой: ближайший маркер в пределах hit-радиуса, иначе
## подпись точки (label_rect). Пустая строка, если попадания нет.
static func marker_at(rect: Rect2, locations: Array, point: Vector2) -> String:
	var markers := layout_markers(rect, locations)
	var best_id := ""
	var best_dist := INF
	for raw_id in markers.keys():
		var marker: Dictionary = markers[raw_id]
		var center: Vector2 = marker["center"]
		var distance := point.distance_to(center)
		if distance <= float(marker["hit_radius"]) and distance < best_dist:
			best_dist = distance
			best_id = String(raw_id)
	if not best_id.is_empty():
		return best_id
	for raw_location in locations:
		if typeof(raw_location) != TYPE_DICTIONARY:
			continue
		var location_id := String((raw_location as Dictionary).get("id", "")).strip_edges()
		if not markers.has(location_id):
			continue
		var label_rect: Rect2 = markers[location_id]["label_rect"]
		if label_rect.has_point(point):
			return location_id
	return ""

## Слоты обывателей у рабочей точки: та же геометрия, что и у героев-жителей
## (алиас `layout_hero_slots` для явных тестов рабочих точек).
static func layout_citizen_slots(rect: Rect2, markers: Dictionary, location_id: String, count: int) -> Array[Dictionary]:
	return layout_hero_slots(rect, markers, location_id, count)

## Слоты обывателей на точке, где также живут герои (например, таверна):
## герои занимают первые `hero_count` слотов, обыватели — следующие, чтобы
## спрайты и подписи не накладывались.
static func layout_citizen_slots_with_heroes(rect: Rect2, markers: Dictionary, location_id: String, hero_count: int, citizen_count: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var heroes := maxi(0, hero_count)
	var citizens := maxi(0, citizen_count)
	if citizens <= 0:
		return result
	var all_slots := layout_hero_slots(rect, markers, location_id, heroes + citizens)
	for index in range(heroes, all_slots.size()):
		result.append(all_slots[index])
	return result

## Слоты героев-жителей вокруг маркера точки: `[{index, feet, sprite_size}]`
## (ноги спрайта — точка привязки). Слоты чередуются слева/справа от маркера
## и ограничиваются прямоугольником сцены.
static func layout_hero_slots(rect: Rect2, markers: Dictionary, location_id: String, count: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if count <= 0 or not markers.has(location_id):
		return result
	var marker: Dictionary = markers[location_id]
	var center: Vector2 = marker["center"]
	var hit := float(marker["hit_radius"])
	var sprite_h := clampf(rect.size.y * 0.17, 30.0, 56.0)
	var sprite_w := sprite_h * 0.75
	var min_x := rect.position.x + sprite_w * 0.5 + 2.0
	var max_x := rect.end.x - sprite_w * 0.5 - 2.0
	var min_y := rect.position.y + sprite_h + 2.0
	var max_y := rect.end.y - 12.0
	for i in range(count):
		var row := floori(float(i) / 2.0)
		var side := -1.0 if i % 2 == 0 else 1.0
		var dx := side * (hit + sprite_w * (0.55 + 0.85 * float(row)))
		var dy := hit * 0.45 + float(row) * sprite_h * 0.30
		var feet := Vector2(
			clampf(center.x + dx, min_x, maxf(min_x, max_x)),
			clampf(center.y + dy, min_y, maxf(min_y, max_y))
		)
		result.append({
			"index": i,
			"feet": feet,
			"sprite_size": Vector2(sprite_w, sprite_h)
		})
	return result

# --- Отрисовка ---------------------------------------------------------------

func _draw() -> void:
	if size.x <= 1.0 or size.y <= 1.0:
		return
	_draw_background()
	if _locations.is_empty():
		_draw_empty()
		return
	var rect := Rect2(Vector2.ZERO, size)
	var markers := layout_markers(rect, _locations)
	_draw_residents(rect, markers)
	_draw_citizens(rect, markers)
	_draw_markers(markers)

func _draw_background() -> void:
	var bg: Texture2D = assets.hub_background() if assets != null else null
	if bg != null:
		var tex_size := bg.get_size()
		if tex_size.x > 0.0 and tex_size.y > 0.0:
			var cover_scale := maxf(size.x / tex_size.x, size.y / tex_size.y)
			var draw_size := tex_size * cover_scale
			var offset := (size - draw_size) * 0.5
			draw_texture_rect(bg, Rect2(offset, draw_size), false)
			return
	draw_rect(Rect2(Vector2.ZERO, size), DEFAULT_BACKGROUND_COLOR)

func _draw_empty() -> void:
	var font: Font = ThemeDB.fallback_font
	if font == null:
		return
	var text := "Хаб недоступен"
	var width := minf(260.0, size.x - 16.0)
	var pos := Vector2((size.x - width) * 0.5, size.y * 0.5)
	draw_string(font, pos + Vector2(1, 1), text, HORIZONTAL_ALIGNMENT_CENTER, width, 14, Color(0.02, 0.03, 0.06, 0.85))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, width, 14, COLOR_MUTED)

func _draw_residents(rect: Rect2, markers: Dictionary) -> void:
	var font: Font = ThemeDB.fallback_font
	var font_size := 9
	for location in _locations:
		if not bool(location.get("heroes_reside", false)):
			continue
		var location_id := String(location.get("id", ""))
		var residents: Array = location.get("residents", [])
		if residents.is_empty():
			continue
		var visible_count := mini(residents.size(), MAX_VISIBLE_RESIDENTS)
		var slots := layout_hero_slots(rect, markers, location_id, visible_count)
		for index in range(mini(slots.size(), residents.size())):
			var resident: Dictionary = residents[index]
			var slot: Dictionary = slots[index]
			var feet: Vector2 = slot["feet"]
			var sprite_size: Vector2 = slot["sprite_size"]
			var hero_id := String(resident.get("id", ""))
			var texture := _sprite_for(hero_id, String(resident.get("class", "")), String(resident.get("rarity", "")))
			if texture != null:
				draw_texture_rect(texture, Rect2(feet.x - sprite_size.x * 0.5, feet.y - sprite_size.y, sprite_size.x, sprite_size.y), false)
			if font != null:
				var name := String(resident.get("name", ""))
				if name.is_empty():
					name = hero_id
				if not name.is_empty():
					var text := _fit_label(font, name, sprite_size.x + 26.0, font_size)
					var label_w := sprite_size.x + 26.0
					var label_x := clampf(feet.x - label_w * 0.5, rect.position.x + 2.0, maxf(rect.position.x + 2.0, rect.end.x - label_w - 2.0))
					var label_y := clampf(feet.y + 10.0, rect.position.y + 10.0, rect.end.y - 2.0)
					draw_string(font, Vector2(label_x + 1.0, label_y + 1.0), text, HORIZONTAL_ALIGNMENT_CENTER, label_w, font_size, Color(0.02, 0.03, 0.06, 0.9))
					draw_string(font, Vector2(label_x, label_y), text, HORIZONTAL_ALIGNMENT_CENTER, label_w, font_size, COLOR_TEXT)

## Обыватели и ремесленники у рабочих точек: спрайт по профессии и редкости,
## золотая метка у назначенных на смену, лёгкое покачивание (idle-эффект),
## имя и маленькая иконка профессии. Детерминировано: покачивание зависит от
## времени `_idle_time` и стабильного хеша id жителя.
func _draw_citizens(rect: Rect2, markers: Dictionary) -> void:
	var font: Font = ThemeDB.fallback_font
	var font_size := 9
	for location in _locations:
		if bool(location.get("locked", false)):
			continue
		var location_id := String(location.get("id", ""))
		var citizens: Array = location.get("citizens", [])
		if citizens.is_empty():
			continue
		var visible_count := mini(citizens.size(), MAX_VISIBLE_CITIZENS)
		var hero_count := 0
		if bool(location.get("heroes_reside", false)):
			hero_count = mini((location.get("residents", []) as Array).size(), MAX_VISIBLE_RESIDENTS)
		var slots := layout_citizen_slots_with_heroes(rect, markers, location_id, hero_count, visible_count)
		for index in range(mini(slots.size(), citizens.size())):
			var citizen: Dictionary = citizens[index]
			var slot: Dictionary = slots[index]
			var feet: Vector2 = slot["feet"]
			var sprite_size: Vector2 = slot["sprite_size"]
			var citizen_id := String(citizen.get("id", ""))
			var assigned := bool(citizen.get("assigned", false))
			var phase := float(_stable_hash(citizen_id)) * 0.001
			var bob := sin(_idle_time * IDLE_SPEED + phase) * IDLE_BOB_AMPLITUDE if _idle_time > 0.0 else 0.0
			var draw_feet := Vector2(feet.x, feet.y + bob)
			var texture := _citizen_sprite_for(String(citizen.get("profession_id", "")), String(citizen.get("rarity", "N")))
			if assigned:
				draw_circle(Vector2(draw_feet.x, draw_feet.y - 1.0), sprite_size.x * 0.42, Color(0.95, 0.77, 0.43, 0.22))
			if texture != null:
				var alpha := CITIZEN_ASSIGNED_ALPHA if assigned else CITIZEN_IDLE_ALPHA
				draw_texture_rect(texture, Rect2(draw_feet.x - sprite_size.x * 0.5, draw_feet.y - sprite_size.y, sprite_size.x, sprite_size.y), false, Color(1, 1, 1, alpha))
			var profession_icon := assets.icon_texture(String(citizen.get("profession_id", ""))) if assets != null else null
			if profession_icon != null:
				var badge := 11.0
				draw_texture_rect(profession_icon, Rect2(draw_feet.x + sprite_size.x * 0.28, draw_feet.y - sprite_size.y * 0.62, badge, badge), false, Color(1, 1, 1, 0.95))
			if assigned:
				draw_arc(Vector2(draw_feet.x, draw_feet.y - sprite_size.y * 0.5), sprite_size.x * 0.46, 0.0, TAU, 16, Color(0.95, 0.77, 0.43, 0.55), 1.4, true)
			if font != null:
				var name := String(citizen.get("name", ""))
				if name.is_empty():
					name = citizen_id
				if not name.is_empty():
					var label_w := sprite_size.x + 26.0
					var text := _fit_label(font, name, label_w, font_size)
					var label_x := clampf(draw_feet.x - label_w * 0.5, rect.position.x + 2.0, maxf(rect.position.x + 2.0, rect.end.x - label_w - 2.0))
					var label_y := clampf(draw_feet.y + 10.0, rect.position.y + 10.0, rect.end.y - 2.0)
					draw_string(font, Vector2(label_x + 1.0, label_y + 1.0), text, HORIZONTAL_ALIGNMENT_CENTER, label_w, font_size, Color(0.02, 0.03, 0.06, 0.9))
					draw_string(font, Vector2(label_x, label_y), text, HORIZONTAL_ALIGNMENT_CENTER, label_w, font_size, COLOR_GOLD if assigned else COLOR_TEXT)

func _citizen_sprite_for(profession_id: String, rarity: String) -> Texture2D:
	var key := "citizen|%s|%s" % [profession_id, rarity]
	if _sprites.has(key):
		return _sprites[key] as Texture2D
	if assets == null:
		return null
	var texture := assets.citizen_sprite_texture(profession_id, rarity)
	_sprites[key] = texture
	return texture

func _draw_markers(markers: Dictionary) -> void:
	var font: Font = ThemeDB.fallback_font
	var label_font_size := 12 if size.y >= 200.0 else 10
	for location in _locations:
		var location_id := String(location.get("id", ""))
		if not markers.has(location_id):
			continue
		var marker: Dictionary = markers[location_id]
		var center: Vector2 = marker["center"]
		var radius := float(marker["radius"])
		var selected := location_id == _selected_id
		var visited := bool(location.get("visited", false))
		var locked := bool(location.get("locked", false))
		var border_color := COLOR_GOLD if selected else (COLOR_ACCENT if visited else COLOR_MUTED)
		if locked and not selected:
			border_color = COLOR_LOCKED
		if selected:
			draw_circle(center, radius + 7.0, Color(0.95, 0.77, 0.43, 0.22))
		draw_circle(center, radius, Color(0.04, 0.07, 0.12, 0.88))
		draw_arc(center, radius, 0.0, TAU, 32, border_color, 2.6 if selected else 1.6, true)
		var icon := assets.icon_texture(String(location.get("icon", ""))) if assets != null else null
		if icon != null:
			var icon_size := radius * 1.15
			var icon_alpha := 0.45 if locked and not selected else 1.0
			draw_texture_rect(icon, Rect2(center - Vector2(icon_size, icon_size) * 0.5, Vector2(icon_size, icon_size)), false, Color(1, 1, 1, icon_alpha))
		if locked:
			_draw_lock_badge(center + Vector2(radius * 0.72, -radius * 0.72), 5.0)
		elif visited and not selected:
			draw_circle(center + Vector2(radius * 0.72, -radius * 0.72), 3.2, COLOR_GOLD)
		if font != null:
			var label_rect: Rect2 = marker["label_rect"]
			var label := String(location.get("name", ""))
			if label.is_empty():
				label = location_id
			var text := _fit_label(font, label, label_rect.size.x, label_font_size)
			var label_color := COLOR_GOLD if selected else (COLOR_TEXT if visited else COLOR_MUTED)
			if locked and not selected:
				label_color = COLOR_LOCKED
			var baseline := Vector2(label_rect.position.x, label_rect.position.y + 12.0)
			draw_string(font, baseline + Vector2(1, 1), text, HORIZONTAL_ALIGNMENT_CENTER, label_rect.size.x, label_font_size, Color(0.02, 0.03, 0.06, 0.9))
			draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_CENTER, label_rect.size.x, label_font_size, label_color)

# Значок закрытой точки (замок): дужка и корпус.
func _draw_lock_badge(center: Vector2, badge_radius: float) -> void:
	draw_circle(center, badge_radius + 2.0, Color(0.02, 0.03, 0.06, 0.92))
	draw_arc(center + Vector2(0.0, -badge_radius * 0.35), badge_radius * 0.55, PI, TAU, 12, COLOR_LOCKED, 1.6, true)
	draw_rect(Rect2(center + Vector2(-badge_radius * 0.75, -badge_radius * 0.15), Vector2(badge_radius * 1.5, badge_radius * 1.15)), COLOR_LOCKED, true)

# --- Ввод ---------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse_event: InputEventMouseButton = event
		if mouse_event.button_index == MOUSE_BUTTON_LEFT and mouse_event.pressed:
			if not select_at(mouse_event.position).is_empty():
				accept_event()
	elif event is InputEventScreenTouch:
		var touch_event: InputEventScreenTouch = event
		if touch_event.pressed:
			if not select_at(touch_event.position).is_empty():
				accept_event()

# --- Вспомогательные ----------------------------------------------------------

func _sprite_for(hero_id: String, hero_class: String, rarity: String) -> Texture2D:
	var key := "%s|%s|%s" % [hero_id, hero_class, rarity]
	if _sprites.has(key):
		return _sprites[key] as Texture2D
	if assets == null:
		return null
	var texture := assets.battle_hero_texture(hero_id, hero_class, rarity)
	_sprites[key] = texture
	return texture

func _has_location(location_id: String) -> bool:
	if location_id.is_empty():
		return false
	for location in _locations:
		if String(location.get("id", "")) == location_id:
			return true
	return false

static func _label_rect(rect: Rect2, center: Vector2, radius: float) -> Rect2:
	var width := clampf(rect.size.x * 0.28, 76.0, 150.0)
	var x := clampf(center.x - width * 0.5, rect.position.x + 2.0, maxf(rect.position.x + 2.0, rect.end.x - width - 2.0))
	var y := center.y + radius + 3.0
	var max_y := maxf(rect.position.y + 2.0, rect.end.y - LABEL_HEIGHT - 2.0)
	y = clampf(y, rect.position.y + 2.0, max_y)
	return Rect2(x, y, width, LABEL_HEIGHT)

static func _fit_label(font: Font, text: String, max_width: float, font_size: int) -> String:
	if font == null or text.is_empty() or max_width <= 0.0:
		return text
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= max_width:
		return text
	var suffix := "…"
	var result := text
	while result.length() > 1:
		result = result.substr(0, result.length() - 1)
		if font.get_string_size(result + suffix, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= max_width:
			return result + suffix
	return suffix

static func _safe_float(value: Variant, fallback: float) -> float:
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		if is_finite(number):
			return number
	elif typeof(value) == TYPE_INT:
		return float(int(value))
	return fallback

## FNV-1a (32 бита) по UTF-16 кодовым единицам строки — стабильная фаза
## idle-покачивания жителя (не зависит от глобального RNG и версии движка).
static func _stable_hash(text: String) -> int:
	var h := 2166136261
	for i in range(text.length()):
		h = h ^ text.unicode_at(i)
		h = (h * 16777619) & 0xFFFFFFFF
	return h & 0xFFFFFFFF
