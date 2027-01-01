extends Control
## 2D-локация «Хаб-лобби» INFINITE TOWER (этап 36, живое лобби — этап 41):
## ночной лагерь гильдии у подножия Башни — оригинальная сцена с
## интерактивными точками (Круг Призыва, таверна, лавка торговца, шатёр
## отряда, доска заказов, Врата Башни, Кухня, Кузница, Мастерская, Лазарет)
## и жителями, которые живут и работают в хабе.
##
## Слой: Presentation. Не содержит игровых правил и не обращается к сессии,
## сохранениям или файлам: получает готовое представление хаба от контроллера
## через `GameView`. Пользовательский выбор точки сообщается сигналом
## `location_selected`; отрисовка и hit-testing детерминированы (никаких
## случайных чисел и системных часов).
##
## Вся графика оригинальная процедурная (`ProceduralArt` + `AssetLibrary`):
## фон `hub_background` 960×360, иконки точек `hub_*`, спрайты героев из
## боевого набора, процедурные спрайты обывателей по профессии. Ассеты, имена
## и образы сторонних игр не используются.
##
## Живое лобби (этап 41):
## - расписание: контроллер передаёт в `schedule` список актёров (герои и
##   обыватели) с их точкой на текущую фазу дня; сцена рисует их у этой точки
##   и плавно перемещает между слотами (интерполяция позиции по времени, без
##   узлов и блокировок логики);
## - реплики: короткие всплывающие пузыри с именем, профессией/классом и
##   настроением (при выборе точки, клике и событиях «Дня гильдии»), не более
##   `MAX_BUBBLES` одновременно, с ограниченным временем жизни;
## - атмосфера: мягкое пульсирующее свечение Круга Призыва, окон таверны и
##   горна кузницы (модуляция альфы от времени анимации).

const AssetLibrary = preload("res://scripts/presentation/ui/asset_library.gd")

signal location_selected(location_id: String)

const MAX_LOCATIONS := 16
const MAX_VISIBLE_RESIDENTS := 4
const MAX_VISIBLE_CITIZENS := 6
const MAX_SCHEDULE_ACTORS := 40
const MAX_BUBBLES := 3
const BUBBLE_TTL := 6.0
const BUBBLE_FADE_TIME := 0.7
const BUBBLE_MAX_TEXT_LENGTH := 140
const BUBBLE_MAX_WIDTH := 210.0
const BUBBLE_MIN_WIDTH := 92.0
const BUBBLE_PADDING := 6.0
const MOVE_SPEED := 6.0
const AMBIENT_SPEED := 1.4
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
## Точки с мягким пульсирующим свечением (модуляция альфы от времени).
const AMBIENT_GLOWS := {
	"hub_summon_circle": Color(0.52, 0.82, 1.0),
	"hub_tavern": Color(1.0, 0.72, 0.38),
	"hub_forge": Color(1.0, 0.56, 0.28)
}
const MOOD_THRESHOLDS := [0, 25, 45, 70, 90]
const MOOD_LABELS := ["подавленное", "тревожное", "ровное", "бодрое", "восторженное"]

var assets: AssetLibrary

var _locations: Array[Dictionary] = []
var _selected_id := ""
var _sprites: Dictionary = {}
# Этап 52: авторские спрайты героев {hero_id: Texture2D} (idle-кадр 48×48 из
# content/heroes) — приоритетнее классового chibi-плейсхолдера; legacy-герои
# отсутствуют в карте и получают прежний fallback.
var _authored_sprites: Dictionary = {}
var _idle_enabled := true
var _ambient_enabled := true
var _idle_time := 0.0
var _phase := ""
var _guild_time := 0
var _actors: Array[Dictionary] = []
var _actor_positions: Dictionary = {}
var _bubbles: Array[Dictionary] = []
var _layout_cache: Dictionary = {}
var _layout_cache_rect := Rect2()
var _layout_cache_version := -1
var _layout_version := 0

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

## Авторские спрайты героев {hero_id: Texture2D} (этап 52): для magnus и других
## authored-героев вместо общего синего chibi-плейсхолдера.
func set_authored_sprites(sprites: Dictionary) -> void:
	var normalized := {}
	if typeof(sprites) == TYPE_DICTIONARY:
		for key in (sprites as Dictionary).keys():
			var hero_id := String(key).strip_edges()
			var texture: Variant = (sprites as Dictionary)[key]
			if not hero_id.is_empty() and texture is Texture2D:
				normalized[hero_id] = texture
	# Аудит N-2: не сбрасываем кэш спрайтов и не перерисовываем, если набор тот же
	# (set_authored_sprites вызывается из GameView на каждом _refresh_ui).
	if normalized == _authored_sprites:
		return
	_authored_sprites = normalized
	_sprites.clear()
	queue_redraw()

func authored_sprite_for(hero_id: String) -> Texture2D:
	var key := hero_id.strip_edges()
	if key.is_empty() or not _authored_sprites.has(key):
		return null
	return _authored_sprites[key] as Texture2D

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout_cache_version = -1
		queue_redraw()

## Лёгкие idle-эффекты жителей (покачивание спрайтов у зданий, плавное
## перемещение к новым слотам, затухание реплик): время накапливается только
## при включённой анимации и наличии жителей/событий в хабе.
## Детерминировано: смещение зависит от времени и стабильного хеша id жителя.
func _process(delta: float) -> void:
	if not _idle_enabled:
		return
	if not _has_animated_content():
		return
	# Скрытый оверлей хаба не тратит кадры на idle-анимацию.
	if not is_inside_tree() or not is_visible_in_tree():
		return
	advance_idle(delta)

## Продвигает время idle-анимации на `delta` секунд: покачивание, плавное
## перемещение актёров к их слотам и затухание пузырей (используется
## `_process` и тестами).
func advance_idle(delta: float) -> void:
	var step := maxf(0.0, delta)
	if step <= 0.0 or not is_finite(step):
		return
	_idle_time += step
	_advance_actor_movement(step)
	_advance_bubbles(step)
	queue_redraw()

func set_idle_animation_enabled(enabled: bool) -> void:
	_idle_enabled = enabled
	_update_processing()

func set_ambient_glow_enabled(enabled: bool) -> void:
	_ambient_enabled = enabled
	queue_redraw()

func idle_time() -> float:
	return _idle_time

func _update_processing() -> void:
	set_process(_idle_enabled and _has_animated_content())

func _has_animated_content() -> bool:
	return _has_citizens() or not _actors.is_empty() or not _bubbles.is_empty()

func _has_citizens() -> bool:
	for location in _locations:
		if not (location.get("citizens", []) as Array).is_empty():
			return true
	return false

# --- Публичный контракт -----------------------------------------------------

## Устанавливает готовое представление хаба от контроллера:
## `{hub, locations:[{id,name,icon,action,description,anchor_x,anchor_y,
## heroes_reside,visited,residents:[{id,name,class,rarity}]}], schedule:
## {phase, guild_time, actors:[...]}}`.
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
	# Расписание (этап 41): фаза, время и актёры на текущих точках.
	var schedule: Dictionary = {}
	var raw_schedule: Variant = view.get("schedule", null)
	if typeof(raw_schedule) == TYPE_DICTIONARY:
		schedule = raw_schedule
	_phase = String(schedule.get("phase", "")).strip_edges()
	_guild_time = maxi(0, int(_safe_float(schedule.get("guild_time", 0), 0.0)))
	_actors = _normalize_actors(schedule.get("actors", []))
	_layout_version += 1
	_layout_cache_version = -1
	_prune_bubbles()
	_update_processing()
	queue_redraw()

## Выбранная (подсвеченная) точка; пустая строка снимает выбор. При смене
## выбора в живом лобби показывается реплика жителя выбранной точки.
func set_selected(location_id: String) -> void:
	var normalized := location_id.strip_edges()
	if not normalized.is_empty() and not _has_location(normalized):
		normalized = ""
	if normalized == _selected_id:
		return
	_selected_id = normalized
	if not _actors.is_empty():
		show_location_bubble(normalized)
	queue_redraw()

func selected_location_id() -> String:
	return _selected_id

func locations() -> Array[Dictionary]:
	return _locations.duplicate(true)

func has_locations() -> bool:
	return not _locations.is_empty()

## Актёры расписания (герои и обыватели на текущих точках); копия.
func actors() -> Array[Dictionary]:
	return _actors.duplicate(true)

func schedule_phase() -> String:
	return _phase

func schedule_time() -> int:
	return _guild_time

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
		# Клик по жителю (мимо маркеров) показывает его реплику, не меняя точку.
		var actor := actor_at(point)
		if not actor.is_empty():
			show_actor_bubble(actor)
		return ""
	if not _actors.is_empty():
		show_location_bubble(id)
	location_selected.emit(id)
	return id

## Актёр расписания под координатой: ключ ближайшего актёра, чей спрайт
## накрывает точку; пустая строка — промах.
func actor_at(point: Vector2) -> String:
	if size.x <= 1.0 or size.y <= 1.0 or _actors.is_empty():
		return ""
	var layout := _actor_layout()
	var best_key := ""
	var best_distance := INF
	for raw_key in layout.keys():
		var key := String(raw_key)
		var entry: Dictionary = layout[raw_key]
		var target_feet: Vector2 = entry["feet"]
		var feet: Vector2 = _actor_positions.get(key, target_feet)
		var sprite_size: Vector2 = entry["sprite_size"]
		var sprite_rect := Rect2(feet.x - sprite_size.x * 0.5, feet.y - sprite_size.y, sprite_size.x, sprite_size.y)
		if not sprite_rect.grow(2.0).has_point(point):
			continue
		var distance := point.distance_to(Vector2(feet.x, feet.y - sprite_size.y * 0.5))
		if distance < best_distance:
			best_distance = distance
			best_key = key
	return best_key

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

## Слоты актёров расписания у точки (этап 41): кандидаты из `layout_hero_slots`
## фильтруются так, чтобы спрайт не наезжал на чужие маркеры и на других
## актёров этой же точки; лишние (при тесноте, например в компактном режиме)
## детерминированно отбрасываются. Все слоты — внутри прямоугольника сцены.
static func layout_actor_slots(rect: Rect2, markers: Dictionary, location_id: String, count: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if count <= 0 or rect.size.x <= 1.0 or rect.size.y <= 1.0 or not markers.has(location_id):
		return result
	var marker: Dictionary = markers[location_id]
	var own_radius := float(marker["radius"])
	var own_center: Vector2 = marker["center"]
	var candidates := layout_hero_slots(rect, markers, location_id, mini(count * 4, 16))
	for raw_candidate in candidates:
		if result.size() >= count:
			break
		var candidate: Dictionary = raw_candidate
		var feet: Vector2 = candidate["feet"]
		var sprite_size: Vector2 = candidate["sprite_size"]
		if not rect.has_point(feet):
			continue
		if feet.y - sprite_size.y < rect.position.y + 1.0:
			continue
		if feet.distance_to(own_center) < own_radius + 2.0:
			continue
		if _feet_blocked(feet, markers, location_id):
			continue
		var overlaps := false
		for placed in result:
			var placed_feet: Vector2 = placed["feet"]
			if feet.distance_to(placed_feet) < sprite_size.x * 0.75:
				overlaps = true
				break
		if overlaps:
			continue
		result.append(candidate)
	return result

## Точка ног свободна от чужих маркеров (расстояние больше их видимого
## радиуса с запасом).
static func _feet_blocked(feet: Vector2, markers: Dictionary, own_location_id: String) -> bool:
	for raw_id in markers.keys():
		var marker_id := String(raw_id)
		if marker_id == own_location_id:
			continue
		var marker: Dictionary = markers[raw_id]
		var center: Vector2 = marker["center"]
		if feet.distance_to(center) < float(marker["radius"]) + 4.0:
			return true
	return false

## Прямоугольник пузыря-реплики над якорем: при нехватке места сверху пузырь
## раскрывается вниз; всегда зажимается в границы сцены.
static func bubble_rect(rect: Rect2, anchor: Vector2, box_size: Vector2) -> Rect2:
	if rect.size.x <= 1.0 or rect.size.y <= 1.0 or box_size.x <= 0.0 or box_size.y <= 0.0:
		return Rect2()
	var width := minf(box_size.x, maxf(1.0, rect.size.x - 4.0))
	var height := minf(box_size.y, maxf(1.0, rect.size.y - 4.0))
	var max_x := maxf(rect.position.x + 2.0, rect.end.x - width - 2.0)
	var x := clampf(anchor.x - width * 0.5, rect.position.x + 2.0, max_x)
	var y := anchor.y - height - 10.0
	if y < rect.position.y + 2.0:
		y = anchor.y + 10.0
	var max_y := maxf(rect.position.y + 2.0, rect.end.y - height - 2.0)
	y = clampf(y, rect.position.y + 2.0, max_y)
	return Rect2(x, y, width, height)

## Размер текста реплики при переносе по словам в пределах `max_width`
## (высота ограничена четырьмя строками — текст заранее подрезается).
static func bubble_text_size(font: Font, text: String, font_size: int, max_width: float) -> Vector2:
	if font == null or text.is_empty() or max_width <= 0.0 or font_size <= 0:
		return Vector2.ZERO
	var measured := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, max_width, font_size)
	return Vector2(minf(max_width, measured.x), minf(measured.y, float(font_size) * 4.5))

## Подпись настроения по значению 0..100 (для пузырей и панели).
static func mood_label(mood: int) -> String:
	var value := clampi(mood, 0, 100)
	var index := 0
	for i in range(MOOD_THRESHOLDS.size()):
		if value >= int(MOOD_THRESHOLDS[i]):
			index = i
	return String(MOOD_LABELS[index])

## Ключ актёра расписания: `kind|id`.
static func actor_key(kind: String, actor_id: String) -> String:
	var normalized_kind := kind.strip_edges()
	var normalized_id := actor_id.strip_edges()
	if normalized_kind.is_empty() or normalized_id.is_empty():
		return ""
	return "%s|%s" % [normalized_kind, normalized_id]

# --- Актёры расписания: разбор, раскладка, движение ----------------------------

# Метаданные всех актёров расписания сохраняются (имя/профессия/настроение нужны
# для пузырей и панели), даже если мест на слотах у точки меньше: размещение по
# слотам ограничивает только `_actor_layout` (`layout_actor_slots`).
func _normalize_actors(raw_actors: Variant) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if typeof(raw_actors) != TYPE_ARRAY:
		return result
	var seen_keys := {}
	for raw_actor in (raw_actors as Array):
		if result.size() >= MAX_SCHEDULE_ACTORS:
			break
		if typeof(raw_actor) != TYPE_DICTIONARY:
			continue
		var actor: Dictionary = raw_actor
		var kind := String(actor.get("kind", "")).strip_edges()
		if kind != "hero" and kind != "citizen":
			continue
		var actor_id := String(actor.get("id", "")).strip_edges()
		var key := actor_key(kind, actor_id)
		if key.is_empty() or seen_keys.has(key):
			continue
		var location_id := String(actor.get("location_id", "")).strip_edges()
		if not _has_location(location_id) or _is_location_locked(location_id):
			continue
		seen_keys[key] = true
		result.append({
			"key": key,
			"kind": kind,
			"id": actor_id,
			"name": String(actor.get("name", "")).strip_edges(),
			"class": String(actor.get("class", "")).strip_edges(),
			"rarity": String(actor.get("rarity", "")).strip_edges(),
			"profession_id": String(actor.get("profession_id", "")).strip_edges(),
			"profession_name": String(actor.get("profession_name", "")).strip_edges(),
			"mastery_level": String(actor.get("mastery_level", "")).strip_edges(),
			"assigned": bool(actor.get("assigned", false)),
			"location_id": location_id,
			"activity": String(actor.get("activity", "")).strip_edges(),
			"quote": String(actor.get("quote", "")).strip_edges(),
			"mood": clampi(int(_safe_float(actor.get("mood", 60), 60.0)), 0, 100),
			"icon": String(actor.get("icon", "")).strip_edges()
		})
	return result

## Раскладка актёров по слотам у их точек: `{key: {feet, sprite_size,
## location_id}}`. Кэшируется на время неизменности размера/данных.
func _actor_layout() -> Dictionary:
	var rect := Rect2(Vector2.ZERO, size)
	if rect.size.x <= 1.0 or rect.size.y <= 1.0 or _actors.is_empty():
		return {}
	if _layout_cache_version == _layout_version and _layout_cache_rect == rect:
		return _layout_cache
	var markers := layout_markers(rect, _locations)
	var by_location := {}
	for actor in _actors:
		var location_id := String(actor.get("location_id", ""))
		if not markers.has(location_id):
			continue
		if not by_location.has(location_id):
			by_location[location_id] = []
		(by_location[location_id] as Array).append(actor)
	var layout := {}
	for raw_location_id in by_location.keys():
		var location_id := String(raw_location_id)
		var list: Array = by_location[raw_location_id]
		var slots := layout_actor_slots(rect, markers, location_id, list.size())
		for index in range(mini(slots.size(), list.size())):
			var actor: Dictionary = list[index]
			var key := String(actor.get("key", ""))
			if key.is_empty():
				continue
			layout[key] = {
				"feet": slots[index]["feet"],
				"sprite_size": slots[index]["sprite_size"],
				"index": index,
				"location_id": location_id
			}
	_layout_cache = layout
	_layout_cache_rect = rect
	_layout_cache_version = _layout_version
	return layout

## Целевые позиции ног актёров (по текущей раскладке); копия.
func actor_slot_positions() -> Dictionary:
	var result := {}
	var layout := _actor_layout()
	for key in layout.keys():
		result[key] = (layout[key] as Dictionary)["feet"]
	return result

## Текущая позиция ног актёра (с учётом плавного перемещения); если актёра
## нет — Vector.INF.
func actor_feet(key_or_id: String) -> Vector2:
	var normalized := key_or_id.strip_edges()
	var key := normalized
	if not normalized.contains("|"):
		for actor in _actors:
			if String(actor.get("id", "")) == normalized:
				key = String(actor.get("key", ""))
				break
	var layout := _actor_layout()
	if not layout.has(key):
		return Vector2.INF
	if _actor_positions.has(key):
		return _actor_positions[key]
	return (layout[key] as Dictionary)["feet"]

func _advance_actor_movement(step: float) -> void:
	if _actors.is_empty():
		_actor_positions.clear()
		return
	var layout := _actor_layout()
	if layout.is_empty():
		_actor_positions.clear()
		return
	for key in _actor_positions.keys():
		if not layout.has(key):
			_actor_positions.erase(key)
	var factor := clampf(1.0 - exp(-MOVE_SPEED * step), 0.0, 1.0)
	if factor <= 0.0:
		return
	for key in layout.keys():
		var target: Vector2 = (layout[key] as Dictionary)["feet"]
		if not _actor_positions.has(key):
			# Первое появление — сразу на слоте (без «полёта» из угла сцены).
			_actor_positions[key] = target
			continue
		var current: Vector2 = _actor_positions[key]
		_actor_positions[key] = current.lerp(target, factor)

# --- Реплики-пузыри ----------------------------------------------------------

## Показать реплику актёру по ключу/идентификатору: текст из цитаты актёра.
func show_actor_bubble(key_or_id: String, ttl: float = BUBBLE_TTL) -> bool:
	var key := _resolve_actor_key(key_or_id)
	if key.is_empty():
		return false
	var actor := _find_actor(key)
	if actor.is_empty():
		return false
	var quote := String(actor.get("quote", "")).strip_edges()
	if quote.is_empty():
		return false
	return show_bubble_for_key(key, quote, ttl)

## Показать реплику жителя выбранной/кликнутой точки (первый актёр на точке).
func show_location_bubble(location_id: String, ttl: float = BUBBLE_TTL) -> bool:
	var normalized := location_id.strip_edges()
	if normalized.is_empty() or _actors.is_empty():
		return false
	for actor in _actors:
		if String(actor.get("location_id", "")) == normalized:
			return show_actor_bubble(String(actor.get("key", "")), ttl)
	return false

## Показать пузырь актёру по ключу `kind|id` (ключ создаётся из kind/id).
## Пузырь без актёра в расписании отклоняется: заголовок обязан содержать имя,
## профессию/класс и настроение (требование живого лобби).
func show_bubble_for_key(key: String, text: String, ttl: float = BUBBLE_TTL) -> bool:
	var normalized_key := key.strip_edges()
	var normalized_text := _bubble_text(text)
	if normalized_key.is_empty() or normalized_text.is_empty():
		return false
	var actor := _find_actor(normalized_key)
	if actor.is_empty():
		return false
	var header := _bubble_header(actor)
	if header.is_empty():
		return false
	var anchor := _fallback_anchor(normalized_key)
	var lifetime := maxf(0.1, ttl if is_finite(ttl) else BUBBLE_TTL)
	var bubble := {
		"key": normalized_key,
		"header": header,
		"text": normalized_text,
		"remaining": lifetime,
		"ttl": lifetime,
		"anchor": anchor
	}
	var replaced := false
	for index in range(_bubbles.size()):
		if String(_bubbles[index].get("key", "")) == normalized_key:
			_bubbles[index] = bubble
			replaced = true
			break
	if not replaced:
		_bubbles.append(bubble)
		while _bubbles.size() > MAX_BUBBLES:
			_bubbles.pop_front()
	_update_processing()
	queue_redraw()
	return true

## Показать пузыри по событиям «Дня гильдии» (список словарей с `kind`
## `work`/`hero` и `citizen_id`/`hero_id`, `text`); возвращает число
## показанных пузырей. Лишние события отбрасываются (не более `MAX_BUBBLES`).
func show_bubbles(raw_events: Variant, ttl: float = BUBBLE_TTL) -> int:
	var shown := 0
	if typeof(raw_events) != TYPE_ARRAY:
		return shown
	var events: Array = raw_events
	# Показываем последние события: они важнее для игрока.
	var start_index := maxi(0, events.size() - MAX_BUBBLES)
	for index in range(start_index, events.size()):
		var raw_event: Variant = events[index]
		if typeof(raw_event) != TYPE_DICTIONARY:
			continue
		var event: Dictionary = raw_event
		var kind := String(event.get("kind", "")).strip_edges()
		var actor_id := ""
		if kind == "hero":
			actor_id = String(event.get("hero_id", "")).strip_edges()
		elif kind == "work" or kind == "citizen":
			kind = "citizen"
			actor_id = String(event.get("citizen_id", "")).strip_edges()
		if actor_id.is_empty():
			var citizen_id := String(event.get("citizen_id", "")).strip_edges()
			if not citizen_id.is_empty():
				kind = "citizen"
				actor_id = citizen_id
			else:
				var hero_id := String(event.get("hero_id", "")).strip_edges()
				if not hero_id.is_empty():
					kind = "hero"
					actor_id = hero_id
		var key := actor_key(kind, actor_id)
		var text := String(event.get("text", "")).strip_edges()
		if key.is_empty() or text.is_empty():
			continue
		if show_bubble_for_key(key, text, ttl):
			shown += 1
	return shown

## Активные пузыри (копия): `[{key, header, text, remaining, ttl, anchor}]`.
func active_bubbles() -> Array[Dictionary]:
	return _bubbles.duplicate(true)

func has_active_bubble(key_or_id: String) -> bool:
	var key := _resolve_actor_key(key_or_id)
	if key.is_empty():
		return false
	for bubble in _bubbles:
		if String(bubble.get("key", "")) == key:
			return true
	return false

func clear_bubbles() -> void:
	if _bubbles.is_empty():
		return
	_bubbles.clear()
	_update_processing()
	queue_redraw()

func _advance_bubbles(step: float) -> void:
	if _bubbles.is_empty():
		return
	var kept: Array[Dictionary] = []
	for bubble in _bubbles:
		var remaining := float(bubble.get("remaining", 0.0)) - step
		if remaining > 0.0:
			bubble["remaining"] = remaining
			kept.append(bubble)
	if kept.size() != _bubbles.size():
		_bubbles = kept
		_update_processing()

func _prune_bubbles() -> void:
	if _bubbles.is_empty():
		return
	var keys := {}
	for actor in _actors:
		keys[String(actor.get("key", ""))] = true
	var kept: Array[Dictionary] = []
	for bubble in _bubbles:
		if keys.has(String(bubble.get("key", ""))):
			kept.append(bubble)
	if kept.size() != _bubbles.size():
		_bubbles = kept
		_update_processing()

func _resolve_actor_key(key_or_id: String) -> String:
	var normalized := key_or_id.strip_edges()
	if normalized.is_empty():
		return ""
	if normalized.contains("|"):
		return normalized
	for actor in _actors:
		if String(actor.get("id", "")) == normalized:
			return String(actor.get("key", ""))
	return ""

func _find_actor(key: String) -> Dictionary:
	for actor in _actors:
		if String(actor.get("key", "")) == key:
			return actor
	return {}

func _bubble_text(text: String) -> String:
	var normalized := text.strip_edges()
	if normalized.length() <= BUBBLE_MAX_TEXT_LENGTH:
		return normalized
	return normalized.substr(0, BUBBLE_MAX_TEXT_LENGTH - 1).strip_edges() + "…"

func _bubble_header(actor: Dictionary) -> String:
	if actor.is_empty():
		return ""
	var parts: Array[String] = []
	var actor_name := String(actor.get("name", "")).strip_edges()
	if actor_name.is_empty():
		actor_name = String(actor.get("id", "")).strip_edges()
	if actor_name.is_empty():
		return ""
	parts.append(actor_name)
	var role := String(actor.get("profession_name", "")).strip_edges()
	if role.is_empty():
		role = String(actor.get("class", "")).strip_edges()
	if not role.is_empty():
		parts.append(role)
	parts.append("настроение: %s" % mood_label(int(actor.get("mood", 60))))
	return " · ".join(parts)

## Запасной якорь пузыря (если актёра уже нет в расписании): центр маркера
## его последней точки или центр сцены.
func _fallback_anchor(key: String) -> Vector2:
	var rect := Rect2(Vector2.ZERO, size)
	if size.x <= 1.0 or size.y <= 1.0:
		return Vector2.ZERO
	var location_id := ""
	for actor in _actors:
		if String(actor.get("key", "")) == key:
			location_id = String(actor.get("location_id", ""))
			break
	if not location_id.is_empty():
		var markers := layout_markers(rect, _locations)
		if markers.has(location_id):
			var marker: Dictionary = markers[location_id]
			var center: Vector2 = marker["center"]
			return center - Vector2(0.0, float(marker["radius"]) + 8.0)
	return Vector2(rect.size.x * 0.5, rect.size.y * 0.5)

# --- Отрисовка ---------------------------------------------------------------

func _draw() -> void:
	if size.x <= 1.0 or size.y <= 1.0:
		return
	_draw_background()
	if _locations.is_empty():
		_draw_empty()
		_draw_bubbles(Rect2(Vector2.ZERO, size))
		return
	var rect := Rect2(Vector2.ZERO, size)
	var markers := layout_markers(rect, _locations)
	if _actors.is_empty():
		_draw_residents(rect, markers)
		_draw_citizens(rect, markers)
	else:
		_draw_actors(rect, markers)
	_draw_ambient(markers)
	_draw_markers(markers)
	_draw_bubbles(rect)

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

## Актёры расписания (этап 41): спрайты героев и обывателей на их текущих
## точках, плавное перемещение (интерполяция позиции), idle-покачивание,
## иконка профессии, имя; назначенные на смену обыватели — с золотой меткой.
func _draw_actors(rect: Rect2, markers: Dictionary) -> void:
	var font: Font = ThemeDB.fallback_font
	var font_size := 9
	var layout := _actor_layout()
	for actor in _actors:
		var key := String(actor.get("key", ""))
		if not layout.has(key):
			continue
		var entry: Dictionary = layout[key]
		var target_feet: Vector2 = entry["feet"]
		# До первого шага анимации (или при отсутствии позиции) актёр рисуется
		# на целевом слоте; затем — на плавно интерполированной позиции.
		var feet: Vector2 = _actor_positions.get(key, target_feet)
		var sprite_size: Vector2 = entry["sprite_size"]
		var bob := _bob_for(key)
		var draw_feet := Vector2(feet.x, feet.y + bob)
		var kind := String(actor.get("kind", ""))
		var assigned := bool(actor.get("assigned", false))
		var texture: Texture2D = null
		if kind == "hero":
			texture = _sprite_for(String(actor.get("id", "")), String(actor.get("class", "")), String(actor.get("rarity", "")))
		else:
			texture = _citizen_sprite_for(String(actor.get("profession_id", "")), String(actor.get("rarity", "N")))
		if kind == "citizen" and assigned:
			draw_circle(Vector2(draw_feet.x, draw_feet.y - 1.0), sprite_size.x * 0.42, Color(0.95, 0.77, 0.43, 0.22))
		if texture != null:
			var alpha := CITIZEN_ASSIGNED_ALPHA if (kind == "hero" or assigned) else CITIZEN_IDLE_ALPHA
			draw_texture_rect(texture, Rect2(draw_feet.x - sprite_size.x * 0.5, draw_feet.y - sprite_size.y, sprite_size.x, sprite_size.y), false, Color(1, 1, 1, alpha))
		if kind == "citizen":
			var icon_name := String(actor.get("icon", "")).strip_edges()
			if icon_name.is_empty():
				icon_name = String(actor.get("profession_id", "")).strip_edges()
			var profession_icon := assets.icon_texture(icon_name) if assets != null else null
			if profession_icon != null:
				var badge := 11.0
				draw_texture_rect(profession_icon, Rect2(draw_feet.x + sprite_size.x * 0.28, draw_feet.y - sprite_size.y * 0.62, badge, badge), false, Color(1, 1, 1, 0.95))
			if assigned:
				draw_arc(Vector2(draw_feet.x, draw_feet.y - sprite_size.y * 0.5), sprite_size.x * 0.46, 0.0, TAU, 16, Color(0.95, 0.77, 0.43, 0.55), 1.4, true)
		if font != null:
			var display_name := String(actor.get("name", "")).strip_edges()
			if display_name.is_empty():
				display_name = String(actor.get("id", "")).strip_edges()
			if not display_name.is_empty():
				var label_w := sprite_size.x + 26.0
				var text := _fit_label(font, display_name, label_w, font_size)
				var label_x := clampf(draw_feet.x - label_w * 0.5, rect.position.x + 2.0, maxf(rect.position.x + 2.0, rect.end.x - label_w - 2.0))
				var label_y := clampf(draw_feet.y + 10.0, rect.position.y + 10.0, rect.end.y - 2.0)
				draw_string(font, Vector2(label_x + 1.0, label_y + 1.0), text, HORIZONTAL_ALIGNMENT_CENTER, label_w, font_size, Color(0.02, 0.03, 0.06, 0.9))
				draw_string(font, Vector2(label_x, label_y), text, HORIZONTAL_ALIGNMENT_CENTER, label_w, font_size, COLOR_GOLD if assigned else COLOR_TEXT)

## Фаза покачивания конкретного актёра/жителя: стабильный хеш ключа.
func _bob_for(key: String) -> float:
	if _idle_time <= 0.0:
		return 0.0
	var phase := float(_stable_hash(key)) * 0.001
	return sin(_idle_time * IDLE_SPEED + phase) * IDLE_BOB_AMPLITUDE

## Атмосферные эффекты (этап 41): мягкое пульсирующее свечение Круга Призыва,
## тёплых окон таверны и горна кузницы. Модуляция альфы детерминирована
## временем анимации и стабильным хешем точки; при выключенной анимации
## (`_idle_time == 0`) эффект не рисуется.
## Точки с атмосферным свечением: только присутствующие в сцене и доступные
## (закрытые до открытия гильдии точки не светятся).
func ambient_glow_ids() -> Array[String]:
	var result: Array[String] = []
	for raw_location_id in AMBIENT_GLOWS.keys():
		var location_id := String(raw_location_id)
		if not _has_location(location_id) or _is_location_locked(location_id):
			continue
		result.append(location_id)
	return result

func _draw_ambient(markers: Dictionary) -> void:
	if not _ambient_enabled or _idle_time <= 0.0:
		return
	for location_id in ambient_glow_ids():
		if not markers.has(location_id):
			continue
		var marker: Dictionary = markers[location_id]
		var center: Vector2 = marker["center"]
		var radius := float(marker["radius"])
		var base: Color = AMBIENT_GLOWS[location_id]
		var phase := float(_stable_hash(location_id) % 1000) * 0.006
		var pulse := 0.5 + 0.5 * sin(_idle_time * AMBIENT_SPEED + phase)
		draw_circle(center, radius * (1.25 + 0.12 * pulse), Color(base.r, base.g, base.b, 0.05 + 0.09 * pulse))
		draw_arc(center, radius * (1.12 + 0.06 * pulse), 0.0, TAU, 24, Color(base.r, base.g, base.b, 0.16 + 0.22 * pulse), 1.2, true)

## Всплывающие реплики (этап 41): пузырь над головой актёра с именем,
## профессией/классом, настроением и коротким текстом; в компактном режиме
## шрифт и ширина уменьшаются, заголовок подрезается по ширине пузыря, при
## пересечении пузыри разводятся вверх; каждый остаётся внутри сцены.
func _draw_bubbles(rect: Rect2) -> void:
	if _bubbles.is_empty():
		return
	var font: Font = ThemeDB.fallback_font
	if font == null:
		return
	var compact := size.y < 220.0
	var text_font_size := 9 if compact else 10
	var header_font_size := 8 if compact else 9
	var max_width := clampf(rect.size.x * 0.30, BUBBLE_MIN_WIDTH, BUBBLE_MAX_WIDTH)
	var layout := _actor_layout()
	var placed: Array[Rect2] = []
	for raw_bubble in _bubbles:
		var bubble: Dictionary = raw_bubble
		var key := String(bubble.get("key", ""))
		var remaining := float(bubble.get("remaining", 0.0))
		var fade := clampf(remaining / BUBBLE_FADE_TIME, 0.0, 1.0)
		if fade <= 0.0:
			continue
		var actor_anchor := _bubble_anchor(key, layout, bubble, rect)
		var header := String(bubble.get("header", ""))
		var header_text := _fit_label(font, header, max_width, header_font_size)
		var text := String(bubble.get("text", ""))
		var header_width := 0.0
		if not header_text.is_empty():
			header_width = minf(max_width, font.get_string_size(header_text, HORIZONTAL_ALIGNMENT_LEFT, -1, header_font_size).x)
		var text_size := bubble_text_size(font, text, text_font_size, max_width)
		var content_width := maxf(header_width, text_size.x)
		var box_width := clampf(content_width + BUBBLE_PADDING * 2.0, BUBBLE_MIN_WIDTH, max_width + BUBBLE_PADDING * 2.0)
		var box_height := text_size.y + BUBBLE_PADDING * 2.0
		if not header_text.is_empty():
			box_height += float(header_font_size) + 2.0
		var box_size := Vector2(box_width, box_height)
		var anchor := actor_anchor
		var box := bubble_rect(rect, anchor, box_size)
		# Разведение пересекающихся пузырей: каждый следующий сдвигается вверх.
		for _attempt in range(_bubbles.size()):
			var overlaps := false
			for other in placed:
				if box.intersects(other):
					overlaps = true
					break
			if not overlaps:
				break
			anchor = Vector2(anchor.x, anchor.y - box_height - 3.0)
			box = bubble_rect(rect, anchor, box_size)
		if box.size.x <= 0.0 or box.size.y <= 0.0:
			continue
		placed.append(box)
		var background := Color(0.05, 0.08, 0.14, 0.92 * fade)
		var border := Color(0.62, 0.86, 0.95, 0.85 * fade)
		draw_rect(box, background, true)
		draw_rect(box, border, false, 1.2)
		_draw_bubble_tail(box, actor_anchor, background)
		var text_x := box.position.x + BUBBLE_PADDING
		var text_y := box.position.y + BUBBLE_PADDING
		if not header_text.is_empty():
			var header_y := minf(box.end.y - 2.0, text_y + float(header_font_size))
			draw_string(font, Vector2(text_x, header_y), header_text, HORIZONTAL_ALIGNMENT_LEFT, max_width, header_font_size, Color(0.95, 0.80, 0.50, fade))
			text_y += float(header_font_size) + 2.0
		draw_multiline_string(font, Vector2(text_x, minf(box.end.y - 2.0, text_y + float(text_font_size))), text, HORIZONTAL_ALIGNMENT_LEFT, max_width, text_font_size, 4, Color(0.90, 0.94, 1.0, fade))

func _draw_bubble_tail(box: Rect2, anchor: Vector2, color: Color) -> void:
	var tail_center_x := clampf(anchor.x, box.position.x + 8.0, box.end.x - 8.0)
	if anchor.y >= box.end.y:
		# Пузырь раскрыт вниз (над актёром не хватило места) — хвостик сверху.
		var top_y := box.position.y
		draw_colored_polygon(PackedVector2Array([
			Vector2(tail_center_x - 4.0, top_y), Vector2(tail_center_x + 4.0, top_y), Vector2(tail_center_x, top_y - 5.0)
		]), color)
	else:
		var bottom_y := box.end.y
		draw_colored_polygon(PackedVector2Array([
			Vector2(tail_center_x - 4.0, bottom_y), Vector2(tail_center_x + 4.0, bottom_y), Vector2(tail_center_x, bottom_y + 5.0)
		]), color)

func _bubble_anchor(key: String, layout: Dictionary, bubble: Dictionary, rect: Rect2) -> Vector2:
	if layout.has(key):
		var entry: Dictionary = layout[key]
		var target_feet: Vector2 = entry["feet"]
		var feet: Vector2 = _actor_positions.get(key, target_feet)
		var sprite_size: Vector2 = entry["sprite_size"]
		return Vector2(feet.x, feet.y - sprite_size.y)
	var fallback: Variant = bubble.get("anchor", null)
	if typeof(fallback) == TYPE_VECTOR2:
		return fallback
	return Vector2(rect.size.x * 0.5, rect.size.y * 0.5)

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
	var authored := authored_sprite_for(hero_id)
	if authored != null:
		return authored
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

# Закрытая до открытия гильдии точка не показывает актёров расписания.
func _is_location_locked(location_id: String) -> bool:
	for location in _locations:
		if String(location.get("id", "")) == location_id:
			return bool(location.get("locked", false))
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
