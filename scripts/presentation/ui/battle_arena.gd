extends Control
## Графическая боевая арена INFINITE TOWER (этап 33, визуальный переворот боя).
##
## Слой: Presentation. Не содержит игровых правил и не обращается к сессии,
## бою, сохранениям или файлам: получает готовые данные/события от контроллера
## игры через `GameView` и рисует оригинальную 2D-сцену
## (фон ночного двора Башни, полноростовые спрайты отряда слева и врагов
## справа, полосы HP, имена, всплывающие числа урона/лечения, выпады,
## дуги ударов, снаряды, ауры, баннеры этажа/победы/поражения).
##
## Вся графика процедурная и оригинальная (`ProceduralArt` + `AssetLibrary`):
## никакие ассеты, имена или образы сторонних игр не используются.
## Анимация детерминирована: состояние меняется только в `set_roster`,
## `sync_state`, `play_event`, `show_result` и `advance(delta)`; время внутри
## эффектов — накопленные `advance`, без ГПСЧ и системных часов.

const AssetLibrary = preload("res://scripts/presentation/ui/asset_library.gd")

const SPRITE_ASPECT := 96.0 / 128.0
# Высота спрайта: 55% высоты арены, но не шире шага переднего ряда
# (0.11 ширины арены на 3 бойца) — так соседние спрайты не перекрываются
# в широком диапазоне размеров (1280×720, 1040×720, 800×450).
const SPRITE_HEIGHT_FACTOR := 0.55
const SPRITE_WIDTH_FACTOR := 0.1467
const SPRITE_HEIGHT_MIN := 46.0
const SPRITE_HEIGHT_MAX := 92.0
const NAME_BASE_FONT_SIZE_WIDE := 11
const NAME_BASE_FONT_SIZE_COMPACT := 9
const NAME_MIN_FONT_SIZE := 8
const DEFAULT_BACKGROUND_COLOR := Color("0b1220")

const LUNGE_TIME := 0.28
const HIT_FLASH_TIME := 0.22
const SHAKE_TIME := 0.24
const CAST_TIME := 0.42
const DEFEAT_TIME := 0.55
const FLOATER_TIME := 0.9
const SLASH_TIME := 0.32
const PROJECTILE_TIME := 0.28
const AURA_TIME := 0.58
const RING_TIME := 0.62
const FOCUS_TIME := 0.95
const INTRO_BANNER_TIME := 1.35
const NOTICE_BANNER_TIME := 0.95
const MAX_EFFECTS := 96

const COLOR_SUCCESS := Color("6fd69a")
const COLOR_DANGER := Color("ff9d9d")
const COLOR_ACCENT := Color("7ed8e8")
const COLOR_GOLD := Color("f2c46d")
const COLOR_TEXT := Color("e6eefc")
const COLOR_MUTED := Color("8ea2c8")
const COLOR_PURPLE := Color("b07cf0")
const COLOR_HEAL := Color("86f0a8")
const COLOR_SHIELD := Color("8fd8ff")

const SPELL_COLORS := {
	"spell_ember_bolt": Color("ff9d6b"),
	"spell_cinder_fan": Color("ffb454"),
	"spell_mending_light": Color("86f0a8"),
	"spell_warding_veil": Color("8fd8ff"),
	"spell_shield_of_faith": Color("8fd8ff"),
	"spell_guiding_bolt": Color("f2c46d"),
}

var assets: AssetLibrary

var _heroes: Array[Dictionary] = []
var _enemies: Array[Dictionary] = []
var _floor := 1
var _roster_signature := ""
var _effects: Array[Dictionary] = []
var _anim_time := 0.0
var _status := "idle"
var _last_summary: Dictionary = {}
var _event_count := 0
var paused := false
var time_scale := 1.0
var _layout_size := Vector2.ZERO
var _layout_hero_count := -1
var _layout_enemy_count := -1
var _cached_hero_slots: Array[Dictionary] = []
var _cached_enemy_slots: Array[Dictionary] = []

func _init() -> void:
	assets = AssetLibrary.new()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	set_process(true)

## Общий загрузчик ассетов (тем же экземпляром пользуется `GameView`).
func set_assets(library: AssetLibrary) -> void:
	if library == null:
		return
	assets = library
	for hero in _heroes:
		hero["sprite"] = _hero_texture(hero)
	for enemy in _enemies:
		enemy["sprite"] = _enemy_texture(enemy)

## Текстура героя на арене: для authored-героя (magnus) — его собственный
## спрайт из content/heroes (sprite_path, 48×48 nearest); иначе (legacy h001..
## g101.., hero_*) — прежний battle_hero_texture (готовый PNG/процедурный
## fallback по id/классу/редкости).
func _hero_texture(hero: Dictionary) -> Texture2D:
	if assets == null:
		return null
	var sprite_path := String(hero.get("sprite_path", "")).strip_edges()
	if not sprite_path.is_empty():
		var authored := assets.texture_from_path(sprite_path)
		if authored != null:
			return authored
	return assets.battle_hero_texture(
		String(hero.get("id", "")),
		String(hero.get("class", "")),
		String(hero.get("rarity", ""))
	)

## Текстура врага: для существ контента (creature_id/sprite_path из EncounterRequest)
## — оригинальный PNG `content/creatures/<id>/sprites/idle.png` через
## `AssetLibrary.texture_from_path`; иначе (legacy-враги по battle_rules) — прежний
## `battle_enemy_texture(name)` (готовый PNG/процедурный fallback по имени).
func _enemy_texture(enemy: Dictionary) -> Texture2D:
	if assets == null:
		return null
	var sprite_path := String(enemy.get("sprite_path", "")).strip_edges()
	if not sprite_path.is_empty():
		var creature_texture := assets.texture_from_path(sprite_path)
		if creature_texture != null:
			return creature_texture
	return assets.battle_enemy_texture(String(enemy.get("name", "")))

func _process(delta: float) -> void:
	if paused or not is_visible_in_tree() or not is_finite(delta) or delta <= 0.0:
		return
	# В покое (без активных анимаций/эффектов/переливки HP) кадры не тратятся.
	if not _needs_frame():
		return
	advance(delta * maxf(0.0, time_scale))

## Пауза визуальных таймеров арены (синхронизируется с паузой боя).
func set_paused(value: bool) -> void:
	paused = value

## Масштаб времени визуальных эффектов (1.0 / 2.0 — как скорость боя).
func set_time_scale(value: float) -> void:
	if is_finite(value) and value > 0.0:
		time_scale = value

func _needs_frame() -> bool:
	for effect in _effects:
		if not bool(effect.get("persistent", false)) and float(effect.get("dur", 0.0)) > 0.0:
			return true
	for unit in _heroes:
		if _unit_animating(unit):
			return true
	for unit in _enemies:
		if _unit_animating(unit):
			return true
	# Лёгкое «дыхание» живых бойцов — только в активном бою.
	return _status == "battle"

# --- Публичный контракт ------------------------------------------------------

## Раскладка слотов бойцов внутри прямоугольника арены.
## `side`: "heroes" (слева, лицом вправо) или "enemies" (справа, лицом влево).
## Чётные индексы — передний ряд (ближе к центру, крупнее), нечётные — задний.
## Чистая функция: результат зависит только от аргументов.
static func layout_slots(rect: Rect2, side: String, count: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if count <= 0:
		return result
	var is_heroes := side == "heroes"
	var front_indices: Array[int] = []
	var back_indices: Array[int] = []
	for i in range(count):
		if i % 2 == 0:
			front_indices.append(i)
		else:
			back_indices.append(i)
	var front_x0 := 0.21 if is_heroes else 0.57
	var front_x1 := 0.43 if is_heroes else 0.79
	var back_x0 := 0.10 if is_heroes else 0.64
	var back_x1 := 0.36 if is_heroes else 0.90
	var y_front := 0.86
	var y_back := 0.70
	var slots: Dictionary = {}
	for row_data in [
		{"indices": front_indices, "depth": 1, "x0": front_x0, "x1": front_x1, "y": y_front, "scale": 1.0, "row": "front"},
		{"indices": back_indices, "depth": 0, "x0": back_x0, "x1": back_x1, "y": y_back, "scale": 0.86, "row": "back"},
	]:
		var indices: Array = row_data["indices"]
		var n := indices.size()
		if n <= 0:
			continue
		for j in range(n):
			var t := 0.5 if n == 1 else float(j) / float(n - 1)
			var x_frac := lerpf(float(row_data["x0"]), float(row_data["x1"]), t)
			var y_frac := float(row_data["y"])
			var idx := int(indices[j])
			slots[idx] = {
				"index": idx,
				"side": "heroes" if is_heroes else "enemies",
				"row": String(row_data["row"]),
				"depth": int(row_data["depth"]),
				"position": Vector2(rect.position.x + x_frac * rect.size.x, rect.position.y + y_frac * rect.size.y),
				"scale": float(row_data["scale"]),
				"x_fraction": x_frac,
				"y_fraction": y_frac,
			}
	for i in range(count):
		result.append(slots[i])
	return result

## Устанавливает состав арены (отряд слева, враги справа) и номер этажа.
## При изменении состава эффекты сбрасываются; при том же составе
## обновляются только HP/живость (анимации продолжаются).
func set_roster(heroes: Array, enemies: Array, floor_number: int = 1) -> void:
	var normalized_heroes := _normalize_units(heroes, "hero")
	var normalized_enemies := _normalize_units(enemies, "enemy")
	var new_floor := maxi(1, floor_number)
	var signature := _signature(normalized_heroes, normalized_enemies, new_floor)
	if signature == _roster_signature:
		_apply_states(normalized_heroes, normalized_enemies)
		queue_redraw()
		return
	_heroes = normalized_heroes
	_enemies = normalized_enemies
	_floor = new_floor
	_roster_signature = signature
	_invalidate_layout()
	_effects.clear()
	_last_summary = {}
	_status = "idle"
	for hero in _heroes:
		hero["sprite"] = _hero_texture(hero)
	for enemy in _enemies:
		enemy["sprite"] = _enemy_texture(enemy)
	queue_redraw()

## Мягкая синхронизация HP/живости без сброса эффектов и без новых VFX.
## Применяется только к тому же составу (совпадение id или имени); при
## несовпадении состава состояние не трогается.
func sync_state(heroes: Array, enemies: Array) -> void:
	var fresh_heroes := _normalize_units(heroes, "hero")
	var fresh_enemies := _normalize_units(enemies, "enemy")
	if _roster_matches(_heroes, fresh_heroes):
		_apply_states_to(_heroes, fresh_heroes)
	if _roster_matches(_enemies, fresh_enemies):
		_apply_states_to(_enemies, fresh_enemies)
	queue_redraw()

func _roster_matches(current: Array[Dictionary], fresh: Array[Dictionary]) -> bool:
	if current.size() != fresh.size():
		return false
	for i in range(current.size()):
		var cur_id := String(current[i].get("id", "")).strip_edges()
		var new_id := String(fresh[i].get("id", "")).strip_edges()
		if not cur_id.is_empty() or not new_id.is_empty():
			if cur_id != new_id:
				return false
		elif String(current[i].get("name", "")) != String(fresh[i].get("name", "")):
			return false
	return true

## Проигрывает визуальный эффект для события боя. Возвращает краткую сводку
## выполненного визуального действия (или `{}` для неизвестных событий).
func play_event(event: Dictionary) -> Dictionary:
	if typeof(event) != TYPE_DICTIONARY:
		return {}
	var event_type := _safe_text(event.get("type", ""), "")
	if event_type.is_empty():
		return {}
	var summary: Dictionary = {}
	match event_type:
		"battle_started":
			_floor = maxi(1, _safe_int(event.get("floor", _floor), _floor))
			_add_banner("ЭТАЖ %d" % _floor, "Испытание начинается", COLOR_ACCENT, INTRO_BANNER_TIME, false)
			_status = "battle"
			summary = {"type": event_type, "floor": _floor, "effect": "banner"}
		"hero_attack":
			summary = _play_hero_attack(event)
		"enemy_attack":
			summary = _play_enemy_attack(event)
		"enemy_defeated":
			summary = _play_enemy_defeated(event)
		"hero_defeated":
			summary = _play_hero_defeated(event)
		"focus_order":
			for i in range(_enemies.size()):
				if bool(_enemies[i].get("alive", true)):
					_add_effect({"kind": "focus", "dur": FOCUS_TIME})
					break
			_add_banner("Тактический приказ", "Сосредоточить огонь", COLOR_ACCENT, NOTICE_BANNER_TIME, false)
			summary = {"type": event_type, "effect": "focus"}
		"order_issued":
			var issued_order_id := _safe_text(event.get("order_id", event.get("order", "")), "")
			var issued_order_name := _safe_text(event.get("order_name", ""), "Приказ")
			if issued_order_id == "focus_target":
				var focus_target_id := _safe_text(event.get("target_id", ""), "")
				var focus_index := -1
				for i in range(_enemies.size()):
					if not bool(_enemies[i].get("alive", true)):
						continue
					if not focus_target_id.is_empty() and _safe_text(_enemies[i].get("id", ""), "") == focus_target_id:
						focus_index = i
						break
					if focus_index < 0:
						focus_index = i
				if focus_index >= 0:
					_add_effect({"kind": "focus", "dur": FOCUS_TIME, "target_index": focus_index})
			_add_banner("ПРИКАЗ", issued_order_name, COLOR_ACCENT, NOTICE_BANNER_TIME, false)
			summary = {"type": event_type, "effect": "order", "order": issued_order_id}
		"order_refused":
			var refused_hero := _safe_text(event.get("hero_name", ""), "Герой")
			var refused_explanation := _safe_text(event.get("explanation", ""), "отказ от приказа")
			_add_banner("ОТКАЗ", "%s: %s" % [refused_hero, refused_explanation], COLOR_DANGER, NOTICE_BANNER_TIME, false)
			summary = {
				"type": event_type,
				"effect": "refusal",
				"hero_id": _safe_text(event.get("hero_id", ""), ""),
				"order": _safe_text(event.get("order_id", event.get("order", "")), ""),
				"reason": _safe_text(event.get("reason", ""), ""),
			}
		"ability_used":
			summary = _play_ability_used(event)
		"spell_cast":
			summary = _play_spell_cast(event)
		"consumable_used":
			summary = _play_consumable_used(event)
		"condition_applied":
			summary = _play_condition_applied(event)
		"condition_expired":
			summary = {"type": event_type, "effect": "none"}
		_:
			return {}
	_event_count += 1
	_last_summary = summary.duplicate(true)
	queue_redraw()
	return summary

## Баннер результата боя (победа/поражение); держится до следующего боя.
## `completed_floor` — фактически пройденный этаж (если > 0): после победы
## `_floor` уже указывает на следующий этаж, а подзаголовок должен называть
## завершённый.
func show_result(victory: bool, completed_floor: int = 0, subtitle_override: String = "") -> void:
	_remove_persistent_banners()
	var floor_for_subtitle := completed_floor if completed_floor > 0 else _floor
	var subtitle_override_text := subtitle_override.strip_edges()
	if victory:
		_status = "victory"
		var victory_subtitle := subtitle_override_text if not subtitle_override_text.is_empty() else "Этаж %d пройден" % floor_for_subtitle
		_add_banner("ПОБЕДА", victory_subtitle, COLOR_GOLD, 0.0, true)
	else:
		_status = "defeat"
		var defeat_subtitle := subtitle_override_text if not subtitle_override_text.is_empty() else "Отряд отступает"
		_add_banner("ПОРАЖЕНИЕ", defeat_subtitle, COLOR_DANGER, 0.0, true)
	_last_summary = {"type": "battle_finished", "victory": victory, "effect": "banner"}
	_event_count += 1
	queue_redraw()

## Полный сброс состояния арены (без состава).
func reset() -> void:
	_heroes.clear()
	_enemies.clear()
	_effects.clear()
	_roster_signature = ""
	_invalidate_layout()
	_floor = 1
	_status = "idle"
	_last_summary = {}
	_event_count = 0
	_anim_time = 0.0
	queue_redraw()

## Продвигает анимацию на `delta` секунд (детерминированно, без реального
## времени). Вызывается из `_process`; тесты могут вызывать напрямую.
func advance(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0:
		return
	_anim_time += delta
	for unit in _heroes:
		_advance_unit(unit, delta)
	for unit in _enemies:
		_advance_unit(unit, delta)
	var kept: Array[Dictionary] = []
	for effect in _effects:
		if bool(effect.get("persistent", false)):
			kept.append(effect)
			continue
		effect["t"] = float(effect.get("t", 0.0)) + delta
		if float(effect["t"]) < float(effect.get("dur", 0.5)):
			kept.append(effect)
	_effects = kept
	queue_redraw()

## Снимок состояния бойцов (без текстур) для тестов/отладки.
func get_units() -> Dictionary:
	return {
		"heroes": _public_units(_heroes),
		"enemies": _public_units(_enemies),
		"floor": _floor,
		"status": _status,
	}

## Копия активных эффектов.
func get_effects() -> Array:
	var copy: Array = []
	for effect in _effects:
		copy.append(effect.duplicate(true))
	return copy

func last_summary() -> Dictionary:
	return _last_summary.duplicate(true)

func effect_count() -> int:
	return _effects.size()

func event_count() -> int:
	return _event_count

## Идёт ли временная анимация (постоянные баннеры результата не считаются).
func is_animating() -> bool:
	for effect in _effects:
		if not bool(effect.get("persistent", false)) and float(effect.get("dur", 0.0)) > 0.0:
			return true
	for unit in _heroes:
		if _unit_animating(unit):
			return true
	for unit in _enemies:
		if _unit_animating(unit):
			return true
	return false

## Позиция ступней бойца в координатах арены (для тестов/отладки).
func unit_slot(side: String, index: int) -> Dictionary:
	var slots := _slots_for(side)
	if index < 0 or index >= slots.size():
		return {}
	return slots[index].duplicate(true)

## Высота спрайта для размера арены: ограничена и высотой, и шириной
## (шаг переднего ряда из 3 бойцов), чтобы спрайты не наезжали друг на друга.
static func sprite_height_for(arena_size: Vector2) -> float:
	if arena_size.x <= 1.0 or arena_size.y <= 1.0:
		return 0.0
	return clampf(minf(arena_size.y * SPRITE_HEIGHT_FACTOR, arena_size.x * SPRITE_WIDTH_FACTOR), SPRITE_HEIGHT_MIN, SPRITE_HEIGHT_MAX)

## Размер спрайта с учётом масштаба ряда (передний 1.0 / задний 0.86).
static func sprite_size_for(arena_size: Vector2, row_scale: float = 1.0) -> Vector2:
	var h := sprite_height_for(arena_size) * clampf(row_scale, 0.1, 1.0)
	return Vector2(h * SPRITE_ASPECT, h)

func sprite_height() -> float:
	return sprite_height_for(size)

## Ширина полосы HP: не шире спрайта и не шире шага соседей ряда.
static func bar_width_for(sprite_width: float, neighbor_gap: float) -> float:
	var base := clampf(sprite_width * 0.86, 32.0, 68.0)
	return minf(base, maxf(28.0, neighbor_gap * 0.92))

## Подгонка подписи под ширину слота: уменьшение кегля до `min_size`, затем
## обрезка с многоточием. Возвращает `{text, size}`; `max_width` — в px.
static func fit_label_text(font: Font, text: String, max_width: float, base_size: int, min_size: int = NAME_MIN_FONT_SIZE) -> Dictionary:
	var result := {"text": text, "size": base_size}
	if font == null or max_width <= 0.0:
		result["size"] = maxi(1, min_size)
		result["text"] = ""
		return result
	var source := text
	var chosen_size := maxi(1, min_size)
	var chosen_text := source
	var size_found := false
	for candidate in range(maxi(min_size, base_size), min_size - 1, -1):
		if font.get_string_size(source, HORIZONTAL_ALIGNMENT_LEFT, -1, candidate).x <= max_width:
			chosen_size = candidate
			chosen_text = source
			size_found = true
			break
	if not size_found:
		chosen_size = maxi(min_size, 1)
		chosen_text = source
		while chosen_text.length() > 1 and font.get_string_size(chosen_text + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, chosen_size).x > max_width:
			chosen_text = chosen_text.substr(0, chosen_text.length() - 1)
		if chosen_text.length() < source.length():
			chosen_text = chosen_text.strip_edges() + "…"
	result["text"] = chosen_text
	result["size"] = chosen_size
	return result

# --- Нормализация данных -----------------------------------------------------

func _normalize_units(source: Array, kind: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for item_variant in source:
		if typeof(item_variant) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = item_variant
		var index := result.size()
		var name_default := "Герой" if kind == "hero" else "Противник"
		var unit_name := _safe_text(item.get("name", ""), name_default)
		var hp_raw := _safe_int(item.get("hp", null), -1)
		var max_hp_raw := _safe_int(item.get("max_hp", null), 0)
		var max_hp := max_hp_raw
		if max_hp < 1:
			max_hp = hp_raw if hp_raw >= 1 else 1
		var hp := clampi(hp_raw if hp_raw >= 0 else max_hp, 0, max_hp)
		var alive := hp > 0
		if typeof(item.get("alive")) == TYPE_BOOL:
			alive = bool(item.get("alive")) and hp > 0
		var unit := {
			"kind": kind,
			"index": index,
			"id": _safe_text(item.get("id", ""), ""),
			"name": unit_name,
			"class": _safe_text(item.get("class", ""), ""),
			"rarity": _safe_text(item.get("rarity", ""), ""),
			"creature_id": _safe_text(item.get("creature_id", ""), ""),
			"variant": _safe_text(item.get("variant", ""), ""),
			"level": maxi(0, _safe_int(item.get("level", 0), 0)),
			"sprite_path": _safe_text(item.get("sprite_path", ""), ""),
			"hp": hp,
			"max_hp": max_hp,
			"alive": alive,
			"display_hp": float(hp),
			"lunge_t": 0.0,
			"flash_t": 0.0,
			"cast_t": 0.0,
			"shake_t": 0.0,
			"defeat_t": 0.0,
			"sprite": null,
		}
		if not alive:
			unit["defeat_t"] = 0.0001
		result.append(unit)
	return result

func _signature(heroes: Array[Dictionary], enemies: Array[Dictionary], floor_number: int) -> String:
	var parts: Array[String] = ["f=%d" % floor_number]
	for side in [heroes, enemies]:
		var side_parts: Array[String] = []
		for unit in side:
			side_parts.append("%s|%s|%s|%s|%s|%s|%s|%s" % [
				String(unit.get("kind", "")),
				String(unit.get("id", "")),
				String(unit.get("name", "")),
				String(unit.get("class", "")),
				String(unit.get("rarity", "")),
				String(unit.get("creature_id", "")),
				String(unit.get("variant", "")),
				String(unit.get("sprite_path", "")),
			])
		parts.append(",".join(side_parts))
	return "||".join(parts)

func _apply_states(new_heroes: Array[Dictionary], new_enemies: Array[Dictionary]) -> void:
	_apply_states_to(_heroes, new_heroes)
	_apply_states_to(_enemies, new_enemies)

func _apply_states_to(target: Array[Dictionary], fresh: Array[Dictionary]) -> void:
	var count := mini(target.size(), fresh.size())
	for i in range(count):
		var unit: Dictionary = target[i]
		var source: Dictionary = fresh[i]
		var new_hp := int(source.get("hp", unit.get("hp", 0)))
		var new_max := int(source.get("max_hp", unit.get("max_hp", 1)))
		var new_alive := bool(source.get("alive", new_hp > 0))
		unit["max_hp"] = maxi(1, new_max)
		unit["hp"] = clampi(new_hp, 0, int(unit["max_hp"]))
		unit["alive"] = new_alive and int(unit["hp"]) > 0
		if bool(unit["alive"]):
			unit["defeat_t"] = 0.0
		elif float(unit.get("defeat_t", 0.0)) <= 0.0:
			unit["defeat_t"] = 0.0001

func _public_units(source: Array[Dictionary]) -> Array:
	var result: Array = []
	for unit in source:
		result.append({
			"kind": String(unit.get("kind", "")),
			"index": int(unit.get("index", 0)),
			"id": String(unit.get("id", "")),
			"name": String(unit.get("name", "")),
			"class": String(unit.get("class", "")),
			"rarity": String(unit.get("rarity", "")),
			"creature_id": String(unit.get("creature_id", "")),
			"variant": String(unit.get("variant", "")),
			"level": int(unit.get("level", 0)),
			"hp": int(unit.get("hp", 0)),
			"max_hp": int(unit.get("max_hp", 1)),
			"alive": bool(unit.get("alive", false)),
			"display_hp": float(unit.get("display_hp", 0.0)),
			"defeat_t": float(unit.get("defeat_t", 0.0)),
			"has_sprite": unit.get("sprite", null) != null,
		})
	return result

func _advance_unit(unit: Dictionary, delta: float) -> void:
	for timer_key in ["lunge_t", "flash_t", "cast_t", "shake_t", "defeat_t"]:
		var value := float(unit.get(timer_key, 0.0))
		if value > 0.0:
			unit[timer_key] = maxf(0.0, value - delta)
	var display_hp := float(unit.get("display_hp", 0.0))
	var target_hp := float(unit.get("hp", 0))
	if not is_equal_approx(display_hp, target_hp):
		var speed := maxf(18.0, float(unit.get("max_hp", 1)) * 0.85)
		unit["display_hp"] = move_toward(display_hp, target_hp, speed * delta)

func _unit_animating(unit: Dictionary) -> bool:
	if not is_equal_approx(float(unit.get("display_hp", 0.0)), float(unit.get("hp", 0))):
		return true
	for timer_key in ["lunge_t", "flash_t", "cast_t", "shake_t", "defeat_t"]:
		if float(unit.get(timer_key, 0.0)) > 0.0:
			return true
	return false

# --- Обработка событий -------------------------------------------------------

func _play_hero_attack(event: Dictionary) -> Dictionary:
	var actor_name := _safe_text(event.get("actor", ""), "")
	var actor_id := _safe_text(event.get("actor_id", ""), "")
	var target_name := _safe_text(event.get("target", ""), "")
	var target_id := _safe_text(event.get("target_id", ""), "")
	var actor_idx := _find_unit(_heroes, actor_name, actor_id)
	var target_idx := _find_unit(_enemies, target_name, target_id)
	var miss := _safe_bool(event.get("miss", false), false)
	var critical := _safe_bool(event.get("critical", false), false)
	var damage := maxi(0, _safe_int(event.get("damage", 0), 0))
	if actor_idx >= 0:
		_heroes[actor_idx]["lunge_t"] = LUNGE_TIME
	if miss:
		if target_idx >= 0:
			_add_floater_at("enemy", target_idx, "Промах", Color("bfe3f2"), 12)
			_add_effect({
				"kind": "slash", "dur": SLASH_TIME,
				"actor_kind": "hero", "actor_index": actor_idx,
				"target_kind": "enemy", "target_index": target_idx,
				"color": Color("bfe3f2"), "strength": 0.6,
			})
		return {
			"type": "hero_attack", "actor_index": actor_idx, "target_index": target_idx,
			"miss": true, "damage": 0, "critical": false, "effect": "miss",
		}
	if target_idx >= 0:
		var target_hp := _safe_int(event.get("target_hp", int(_enemies[target_idx].get("hp", 0))), 0)
		_enemies[target_idx]["hp"] = clampi(target_hp, 0, int(_enemies[target_idx].get("max_hp", 1)))
		_enemies[target_idx]["flash_t"] = HIT_FLASH_TIME
		_enemies[target_idx]["shake_t"] = SHAKE_TIME
		var floater_text := ("КРИТ -%d" % damage) if critical else ("-%d" % damage)
		_add_floater_at("enemy", target_idx, floater_text, COLOR_GOLD if critical else COLOR_TEXT, 17 if critical else 13)
		_add_effect({
			"kind": "slash", "dur": SLASH_TIME,
			"actor_kind": "hero", "actor_index": actor_idx,
			"target_kind": "enemy", "target_index": target_idx,
			"color": COLOR_GOLD if critical else Color("d8f2ff"),
			"strength": 1.35 if critical else 1.0,
		})
	return {
		"type": "hero_attack", "actor_index": actor_idx, "target_index": target_idx,
		"miss": false, "damage": damage, "critical": critical, "effect": "slash",
	}

func _play_enemy_attack(event: Dictionary) -> Dictionary:
	var actor_name := _safe_text(event.get("actor", ""), "")
	var actor_id := _safe_text(event.get("actor_id", ""), "")
	var target_name := _safe_text(event.get("target", ""), "")
	var target_id := _safe_text(event.get("target_id", ""), "")
	var actor_idx := _find_unit(_enemies, actor_name, actor_id)
	var target_idx := _find_unit(_heroes, target_name, target_id)
	var miss := _safe_bool(event.get("miss", false), false)
	var damage := maxi(0, _safe_int(event.get("damage", 0), 0))
	if actor_idx >= 0:
		_enemies[actor_idx]["lunge_t"] = LUNGE_TIME
	if miss:
		if target_idx >= 0:
			_add_floater_at("hero", target_idx, "Промах", Color("bfe3f2"), 12)
			_add_effect({
				"kind": "slash", "dur": SLASH_TIME,
				"actor_kind": "enemy", "actor_index": actor_idx,
				"target_kind": "hero", "target_index": target_idx,
				"color": Color("bfe3f2"), "strength": 0.6,
			})
		return {
			"type": "enemy_attack", "actor_index": actor_idx, "target_index": target_idx,
			"miss": true, "damage": 0, "effect": "miss",
		}
	if target_idx >= 0:
		var target_hp := _safe_int(event.get("target_hp", maxi(0, int(_heroes[target_idx].get("hp", 0)) - damage)), 0)
		_heroes[target_idx]["hp"] = clampi(target_hp, 0, int(_heroes[target_idx].get("max_hp", 1)))
		_heroes[target_idx]["flash_t"] = HIT_FLASH_TIME
		_heroes[target_idx]["shake_t"] = SHAKE_TIME
		_add_floater_at("hero", target_idx, "-%d" % damage, COLOR_DANGER, 13)
		_add_effect({
			"kind": "slash", "dur": SLASH_TIME,
			"actor_kind": "enemy", "actor_index": actor_idx,
			"target_kind": "hero", "target_index": target_idx,
			"color": Color("ff8f8f"), "strength": 1.0,
		})
	return {
		"type": "enemy_attack", "actor_index": actor_idx, "target_index": target_idx,
		"miss": false, "damage": damage, "effect": "slash",
	}

func _play_enemy_defeated(event: Dictionary) -> Dictionary:
	var target_name := _safe_text(event.get("target", ""), "")
	var target_id := _safe_text(event.get("target_id", ""), "")
	var idx := _find_unit(_enemies, target_name, target_id)
	if idx >= 0:
		_enemies[idx]["hp"] = 0
		_enemies[idx]["alive"] = false
		_enemies[idx]["defeat_t"] = DEFEAT_TIME
		_add_floater_at("enemy", idx, "Повержен", COLOR_GOLD, 12)
		_add_effect({
			"kind": "ring", "dur": RING_TIME,
			"target_kind": "enemy", "target_index": idx, "color": COLOR_GOLD,
		})
	return {"type": "enemy_defeated", "target_index": idx, "effect": "defeat"}

func _play_hero_defeated(event: Dictionary) -> Dictionary:
	var target_name := _safe_text(event.get("target", ""), "")
	var target_id := _safe_text(event.get("target_id", ""), "")
	var idx := _find_unit(_heroes, target_name, target_id)
	if idx >= 0:
		_heroes[idx]["hp"] = 0
		_heroes[idx]["alive"] = false
		_heroes[idx]["defeat_t"] = DEFEAT_TIME
		_heroes[idx]["shake_t"] = SHAKE_TIME
		_add_floater_at("hero", idx, "Выведен из строя", COLOR_DANGER, 11)
		_add_effect({
			"kind": "ring", "dur": RING_TIME,
			"target_kind": "hero", "target_index": idx, "color": COLOR_DANGER,
		})
	return {"type": "hero_defeated", "target_index": idx, "effect": "defeat"}

func _play_ability_used(event: Dictionary) -> Dictionary:
	var actor_name := _safe_text(event.get("actor", ""), "")
	var actor_id := _safe_text(event.get("actor_id", ""), "")
	var idx := _find_unit(_heroes, actor_name, actor_id)
	var heal := maxi(0, _safe_int(event.get("heal", 0), 0))
	var slot_restored := maxi(0, _safe_int(event.get("slot_restored", 0), 0))
	var ability_name := _safe_text(event.get("ability_name", ""), "Способность")
	if idx < 0:
		return {"type": "ability_used", "actor_index": idx, "effect": "none"}
	var unit: Dictionary = _heroes[idx]
	unit["cast_t"] = CAST_TIME
	if heal > 0:
		unit["hp"] = clampi(_safe_int(event.get("hp", int(unit.get("hp", 0)) + heal), int(unit.get("hp", 0)) + heal), 0, int(unit.get("max_hp", 1)))
		_add_floater_at("hero", idx, "+%d" % heal, COLOR_HEAL, 14)
		_add_effect({"kind": "aura", "dur": AURA_TIME, "target_kind": "hero", "target_index": idx, "color": COLOR_HEAL})
		return {"type": "ability_used", "actor_index": idx, "heal": heal, "effect": "heal"}
	if slot_restored > 0:
		_add_floater_at("hero", idx, "Ячейка +%d" % slot_restored, COLOR_ACCENT, 12)
		_add_effect({"kind": "aura", "dur": AURA_TIME, "target_kind": "hero", "target_index": idx, "color": COLOR_ACCENT})
		return {"type": "ability_used", "actor_index": idx, "slot_restored": slot_restored, "effect": "restore"}
	_add_floater_at("hero", idx, ability_name, COLOR_GOLD, 12)
	_add_effect({"kind": "aura", "dur": AURA_TIME, "target_kind": "hero", "target_index": idx, "color": COLOR_GOLD})
	return {"type": "ability_used", "actor_index": idx, "ability_id": _safe_text(event.get("ability_id", ""), ""), "effect": "buff"}

func _play_spell_cast(event: Dictionary) -> Dictionary:
	var actor_name := _safe_text(event.get("actor", ""), "")
	var actor_id := _safe_text(event.get("actor_id", ""), "")
	var actor_idx := _find_unit(_heroes, actor_name, actor_id)
	var category := _safe_text(event.get("category", ""), "")
	var spell_id := _safe_text(event.get("spell_id", ""), "")
	var spell_name := _safe_text(event.get("spell_name", ""), "Заклинание")
	var heal := maxi(0, _safe_int(event.get("heal", 0), 0))
	var damage := maxi(0, _safe_int(event.get("damage", 0), 0))
	var defense_bonus := maxi(0, _safe_int(event.get("defense_bonus", 0), 0))
	var color: Color = COLOR_ACCENT
	if SPELL_COLORS.has(spell_id):
		color = SPELL_COLORS[spell_id]
	if actor_idx >= 0:
		_heroes[actor_idx]["cast_t"] = CAST_TIME
	if category == "defense" or (category.is_empty() and defense_bonus > 0 and heal <= 0 and damage <= 0):
		if actor_idx >= 0:
			_add_floater_at("hero", actor_idx, "Защита +%d" % defense_bonus if defense_bonus > 0 else spell_name, COLOR_SHIELD, 12)
			_add_effect({"kind": "aura", "dur": AURA_TIME, "target_kind": "hero", "target_index": actor_idx, "color": COLOR_SHIELD})
		return {"type": "spell_cast", "actor_index": actor_idx, "category": "defense", "effect": "defense"}
	if category == "buff":
		if actor_idx >= 0:
			_add_floater_at("hero", actor_idx, spell_name, color, 12)
			_add_effect({"kind": "aura", "dur": AURA_TIME, "target_kind": "hero", "target_index": actor_idx, "color": color})
		return {"type": "spell_cast", "actor_index": actor_idx, "category": "buff", "effect": "buff"}
	if category == "heal" or (category.is_empty() and heal > 0):
		if actor_idx >= 0:
			_heroes[actor_idx]["hp"] = clampi(_safe_int(event.get("hp", int(_heroes[actor_idx].get("hp", 0)) + heal), int(_heroes[actor_idx].get("hp", 0)) + heal), 0, int(_heroes[actor_idx].get("max_hp", 1)))
			_add_floater_at("hero", actor_idx, "+%d" % heal, COLOR_HEAL, 14)
			_add_effect({"kind": "aura", "dur": AURA_TIME, "target_kind": "hero", "target_index": actor_idx, "color": COLOR_HEAL})
		return {"type": "spell_cast", "actor_index": actor_idx, "category": "heal", "heal": heal, "effect": "heal"}
	var target_name := _safe_text(event.get("target", ""), "")
	var target_id := _safe_text(event.get("target_id", ""), "")
	var target_idx := _find_unit(_enemies, target_name, target_id)
	var area := _safe_bool(event.get("area", false), false)
	var saved := _safe_bool(event.get("saved", false), false)
	if target_idx >= 0:
		var target_hp := _safe_int(event.get("target_hp", int(_enemies[target_idx].get("hp", 0))), 0)
		_enemies[target_idx]["hp"] = clampi(target_hp, 0, int(_enemies[target_idx].get("max_hp", 1)))
		_enemies[target_idx]["flash_t"] = HIT_FLASH_TIME
		_enemies[target_idx]["shake_t"] = SHAKE_TIME
		_add_floater_at("enemy", target_idx, "-%d" % damage, color, 14)
		_add_effect({
			"kind": "projectile", "dur": PROJECTILE_TIME,
			"actor_kind": "hero", "actor_index": actor_idx,
			"target_kind": "enemy", "target_index": target_idx,
			"color": color, "area": area,
		})
		_add_effect({
			"kind": "slash", "dur": SLASH_TIME,
			"actor_kind": "hero", "actor_index": actor_idx,
			"target_kind": "enemy", "target_index": target_idx,
			"color": color, "strength": 1.25 if area else 0.95, "delay": PROJECTILE_TIME * 0.8,
		})
	return {
		"type": "spell_cast", "actor_index": actor_idx, "target_index": target_idx,
		"category": "damage", "spell_id": spell_id, "damage": damage, "area": area,
		"saved": saved, "effect": "spell_damage",
	}

func _play_consumable_used(event: Dictionary) -> Dictionary:
	var actor_name := _safe_text(event.get("actor", ""), "")
	var actor_id := _safe_text(event.get("actor_id", ""), "")
	var idx := _find_unit(_heroes, actor_name, actor_id)
	var heal := maxi(0, _safe_int(event.get("heal", 0), 0))
	if idx >= 0:
		var unit: Dictionary = _heroes[idx]
		unit["cast_t"] = CAST_TIME
		unit["hp"] = clampi(_safe_int(event.get("hp", int(unit.get("hp", 0)) + heal), int(unit.get("hp", 0)) + heal), 0, int(unit.get("max_hp", 1)))
		_add_floater_at("hero", idx, "+%d" % heal, COLOR_HEAL, 14)
		_add_effect({"kind": "aura", "dur": AURA_TIME, "target_kind": "hero", "target_index": idx, "color": COLOR_HEAL})
	return {"type": "consumable_used", "actor_index": idx, "heal": heal, "effect": "consume"}

func _play_condition_applied(event: Dictionary) -> Dictionary:
	var target_name := _safe_text(event.get("target", ""), "")
	var target_id := _safe_text(event.get("target_id", ""), "")
	var hero_idx := _find_unit(_heroes, target_name, target_id)
	var enemy_idx := -1
	if hero_idx < 0:
		enemy_idx = _find_unit(_enemies, target_name, target_id)
	var condition_name := _safe_text(event.get("condition_name", ""), _safe_text(event.get("condition_id", "состояние"), "состояние"))
	if hero_idx >= 0:
		_add_floater_at("hero", hero_idx, "«%s»" % condition_name, COLOR_PURPLE, 11)
		_add_effect({"kind": "ring", "dur": RING_TIME, "target_kind": "hero", "target_index": hero_idx, "color": COLOR_PURPLE})
	elif enemy_idx >= 0:
		_add_floater_at("enemy", enemy_idx, "«%s»" % condition_name, COLOR_PURPLE, 11)
		_add_effect({"kind": "ring", "dur": RING_TIME, "target_kind": "enemy", "target_index": enemy_idx, "color": COLOR_PURPLE})
	return {
		"type": "condition_applied", "hero_index": hero_idx, "enemy_index": enemy_idx,
		"condition_id": _safe_text(event.get("condition_id", ""), ""), "effect": "condition",
	}

# --- Эффекты -----------------------------------------------------------------

func _add_effect(effect: Dictionary) -> void:
	if not effect.has("t"):
		effect["t"] = 0.0
	_effects.append(effect)
	var guard := 0
	while _effects.size() > MAX_EFFECTS and guard < MAX_EFFECTS:
		var removed := false
		for i in range(_effects.size()):
			if not bool(_effects[i].get("persistent", false)):
				_effects.remove_at(i)
				removed = true
				break
		if not removed:
			break
		guard += 1

func _add_floater_at(target_kind: String, target_index: int, text: String, color: Color, font_size: int) -> void:
	if text.strip_edges().is_empty():
		return
	_add_effect({
		"kind": "floater", "dur": FLOATER_TIME, "text": text, "color": color,
		"font_size": font_size, "target_kind": target_kind, "target_index": target_index,
	})

func _add_banner(text: String, subtitle: String, color: Color, duration: float, persistent: bool) -> void:
	# Постоянный баннер результата заменяет все прежние баннеры; временный
	# баннер заменяет только другие временные (постоянный результат остаётся).
	var kept: Array[Dictionary] = []
	for effect in _effects:
		if String(effect.get("kind", "")) == "banner":
			if persistent or not bool(effect.get("persistent", false)):
				continue
		kept.append(effect)
	_effects = kept
	_add_effect({
		"kind": "banner", "dur": duration, "text": text, "subtitle": subtitle,
		"color": color, "persistent": persistent,
	})

func _remove_persistent_banners() -> void:
	var kept: Array[Dictionary] = []
	for effect in _effects:
		if String(effect.get("kind", "")) == "banner" and bool(effect.get("persistent", false)):
			continue
		kept.append(effect)
	_effects = kept

# --- Поиск бойцов ------------------------------------------------------------

func _find_unit(units: Array[Dictionary], name: String, id: String) -> int:
	var normalized_name := name.strip_edges()
	var normalized_id := id.strip_edges()
	if not normalized_id.is_empty():
		for i in range(units.size()):
			if String(units[i].get("id", "")).strip_edges() == normalized_id:
				return i
	if normalized_name.is_empty():
		return -1
	for i in range(units.size()):
		if String(units[i].get("name", "")).strip_edges() == normalized_name and bool(units[i].get("alive", false)):
			return i
	for i in range(units.size()):
		if String(units[i].get("name", "")).strip_edges() == normalized_name:
			return i
	return -1

# --- Вспомогательные преобразования -----------------------------------------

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

func _safe_bool(value: Variant, fallback: bool) -> bool:
	if typeof(value) == TYPE_BOOL:
		return bool(value)
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		return float(value) != 0.0
	if typeof(value) == TYPE_STRING:
		var lower := String(value).strip_edges().to_lower()
		if lower == "true" or lower == "1":
			return true
		if lower == "false" or lower == "0" or lower.is_empty():
			return false
	return fallback

# --- Геометрия и отрисовка ---------------------------------------------------

func _invalidate_layout() -> void:
	_layout_size = Vector2.ZERO
	_layout_hero_count = -1
	_layout_enemy_count = -1
	_cached_hero_slots = []
	_cached_enemy_slots = []

func _ensure_layout() -> void:
	if size.x <= 1.0 or size.y <= 1.0:
		_cached_hero_slots = []
		_cached_enemy_slots = []
		_layout_size = size
		_layout_hero_count = _heroes.size()
		_layout_enemy_count = _enemies.size()
		return
	if _layout_size.is_equal_approx(size) and _layout_hero_count == _heroes.size() and _layout_enemy_count == _enemies.size():
		return
	_layout_size = size
	_layout_hero_count = _heroes.size()
	_layout_enemy_count = _enemies.size()
	var rect := Rect2(Vector2.ZERO, size)
	_cached_hero_slots = layout_slots(rect, "heroes", _heroes.size())
	_cached_enemy_slots = layout_slots(rect, "enemies", _enemies.size())

func _slots_for(side: String) -> Array[Dictionary]:
	_ensure_layout()
	if side == "enemies":
		return _cached_enemy_slots
	return _cached_hero_slots

func _unit_row_scale(side: String, index: int) -> float:
	var slots := _slots_for(side)
	if index < 0 or index >= slots.size():
		return 0.0
	return float(slots[index].get("scale", 1.0))

func _unit_feet(side: String, index: int) -> Vector2:
	var units: Array[Dictionary] = _enemies if side == "enemies" else _heroes
	if index < 0 or index >= units.size():
		return Vector2.ZERO
	var slots := _slots_for(side)
	if index >= slots.size():
		return Vector2.ZERO
	var feet: Vector2 = slots[index].get("position", Vector2.ZERO)
	var unit: Dictionary = units[index]
	var scale_factor := float(slots[index].get("scale", 1.0))
	var lunge_offset := 0.0
	var lunge_t := float(unit.get("lunge_t", 0.0))
	if lunge_t > 0.0:
		var progress := 1.0 - lunge_t / LUNGE_TIME
		var direction := 1.0 if side == "heroes" else -1.0
		lunge_offset = sin(progress * PI) * 26.0 * scale_factor * direction
	var shake_x := 0.0
	var shake_t := float(unit.get("shake_t", 0.0))
	if shake_t > 0.0:
		var shake_progress := 1.0 - shake_t / SHAKE_TIME
		shake_x = sin(shake_progress * PI * 6.0) * 3.2 * (1.0 - shake_progress * 0.5)
	var bob := 0.0
	if _status == "battle" and bool(unit.get("alive", false)) and float(unit.get("defeat_t", 0.0)) <= 0.0:
		bob = sin(_anim_time * 2.1 + float(index) * 1.3) * 1.4 * scale_factor
	return feet + Vector2(lunge_offset + shake_x, bob)

func _unit_sprite_size(side: String, index: int) -> Vector2:
	var slots := _slots_for(side)
	if index < 0 or index >= slots.size():
		return Vector2.ZERO
	return sprite_size_for(size, float(slots[index].get("scale", 1.0)))

func _draw() -> void:
	if size.x <= 1.0 or size.y <= 1.0:
		return
	_ensure_layout()
	_draw_background()
	_draw_units()
	_draw_unit_labels()
	_draw_effects()
	_draw_floor_badge()
	_draw_empty_hint()
	_draw_banners()

func _draw_background() -> void:
	var bg: Texture2D = assets.arena_background() if assets != null else null
	if bg != null:
		var tex_size := bg.get_size()
		if tex_size.x > 0.0 and tex_size.y > 0.0:
			var cover_scale := maxf(size.x / tex_size.x, size.y / tex_size.y)
			var draw_size := tex_size * cover_scale
			var offset := (size - draw_size) * 0.5
			draw_texture_rect(bg, Rect2(offset, draw_size), false)
			return
	draw_rect(Rect2(Vector2.ZERO, size), DEFAULT_BACKGROUND_COLOR)

func _draw_units() -> void:
	var entries: Array[Dictionary] = []
	for side in ["heroes", "enemies"]:
		var units: Array[Dictionary] = _enemies if side == "enemies" else _heroes
		var slots := _slots_for(side)
		for i in range(mini(units.size(), slots.size())):
			entries.append({
				"side": side, "index": i, "depth": int(slots[i].get("depth", 1)),
				"row": String(slots[i].get("row", "front")),
			})
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ad := int(a["depth"])
		var bd := int(b["depth"])
		if ad != bd:
			return ad < bd
		if String(a["side"]) != String(b["side"]):
			return String(a["side"]) == "heroes"
		return int(a["index"]) < int(b["index"])
	)
	for entry in entries:
		var side := String(entry["side"])
		var index := int(entry["index"])
		var units: Array[Dictionary] = _enemies if side == "enemies" else _heroes
		var unit: Dictionary = units[index]
		var texture: Texture2D = unit.get("sprite", null)
		if texture == null:
			continue
		var sprite_size := _unit_sprite_size(side, index)
		if sprite_size.x <= 0.0 or sprite_size.y <= 0.0:
			continue
		var feet := _unit_feet(side, index)
		var modulate := Color(1, 1, 1, 1)
		var tilt := 0.0
		var defeat_t := float(unit.get("defeat_t", 0.0))
		var alive := bool(unit.get("alive", false))
		if defeat_t > 0.0 or not alive:
			var progress := 1.0 - clampf(defeat_t / DEFEAT_TIME, 0.0, 1.0)
			if not alive and defeat_t <= 0.0:
				progress = 1.0
			modulate = Color(0.72, 0.76, 0.86, clampf(1.0 - progress * 0.58, 0.38, 1.0))
			tilt = progress * 1.05 * (-1.0 if side == "heroes" else 1.0)
			feet.y += progress * sprite_size.y * 0.10
		var flash_t := float(unit.get("flash_t", 0.0))
		if flash_t > 0.0:
			var flash := clampf(flash_t / HIT_FLASH_TIME, 0.0, 1.0)
			var boost := 1.0 + 0.85 * flash
			modulate = Color(modulate.r * boost, modulate.g * boost, modulate.b * boost, modulate.a)
		var draw_scale := 1.0
		var cast_t := float(unit.get("cast_t", 0.0))
		if cast_t > 0.0:
			var cast_progress := 1.0 - cast_t / CAST_TIME
			draw_scale = 1.0 + 0.05 * sin(cast_progress * PI)
		# Пропорции текстуры сохраняются (существа контента 48×48 не сплющиваются
		# под 96×128): вписываем в слот по меньшей стороне, низ по ступням.
		var draw_w := sprite_size.x
		var draw_h := sprite_size.y
		var tex_size := texture.get_size()
		if tex_size.x > 0.0 and tex_size.y > 0.0:
			var tex_aspect := tex_size.x / tex_size.y
			var box_aspect := sprite_size.x / sprite_size.y
			if tex_aspect > box_aspect:
				draw_w = sprite_size.x
				draw_h = draw_w / tex_aspect
			else:
				draw_h = sprite_size.y
				draw_w = draw_h * tex_aspect
		draw_set_transform(feet, tilt, Vector2(draw_scale, draw_scale))
		draw_texture_rect(texture, Rect2(-draw_w * 0.5, -draw_h, draw_w, draw_h), false, modulate)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## Минимальное расстояние между центрами соседей того же ряда (px) — чтобы
## полосы HP и подписи не наезжали друг на друга. Для одинокого бойца ряда —
## безопасный предел по ширине арены.
func _row_slot_gap(side: String, index: int) -> float:
	var slots := _slots_for(side)
	if index < 0 or index >= slots.size():
		return 120.0
	var row := String(slots[index].get("row", "front"))
	var x := (slots[index].get("position", Vector2.ZERO) as Vector2).x
	var min_gap := 120.0
	var found_neighbor := false
	for i in range(slots.size()):
		if i == index:
			continue
		if String(slots[i].get("row", "front")) != row:
			continue
		var other_x := (slots[i].get("position", Vector2.ZERO) as Vector2).x
		var gap := absf(other_x - x)
		if gap > 0.5:
			min_gap = minf(min_gap, gap)
			found_neighbor = true
	if not found_neighbor:
		min_gap = clampf(size.x * 0.24, 60.0, 140.0)
	return min_gap

func _draw_unit_labels() -> void:
	var font: Font = ThemeDB.fallback_font
	var base_font_size := NAME_BASE_FONT_SIZE_WIDE if size.y >= 150.0 else NAME_BASE_FONT_SIZE_COMPACT
	for side in ["heroes", "enemies"]:
		var units: Array[Dictionary] = _enemies if side == "enemies" else _heroes
		for i in range(units.size()):
			var unit: Dictionary = units[i]
			var sprite_size := _unit_sprite_size(side, i)
			if sprite_size.x <= 0.0 or sprite_size.y <= 0.0:
				continue
			var feet := _unit_feet(side, i)
			var max_hp := maxi(1, int(unit.get("max_hp", 1)))
			var ratio := clampf(float(unit.get("display_hp", 0.0)) / float(max_hp), 0.0, 1.0)
			var gap := _row_slot_gap(side, i)
			var bar_w := bar_width_for(sprite_size.x, gap)
			var bar_h := 6.0
			var bar_x := clampf(feet.x - bar_w * 0.5, 2.0, maxf(2.0, size.x - bar_w - 2.0))
			var bar_y := clampf(feet.y - sprite_size.y - 11.0, 4.0, maxf(4.0, size.y - 16.0))
			draw_rect(Rect2(bar_x - 1.0, bar_y - 1.0, bar_w + 2.0, bar_h + 2.0), Color(0.02, 0.03, 0.06, 0.86))
			draw_rect(Rect2(bar_x, bar_y, bar_w, bar_h), Color(0.12, 0.17, 0.27, 0.95))
			if ratio > 0.0:
				var fill_color: Color = COLOR_DANGER
				if side == "heroes":
					fill_color = COLOR_SUCCESS if ratio > 0.35 else COLOR_GOLD
				var fill_w := maxf(1.0, bar_w * ratio)
				draw_rect(Rect2(bar_x, bar_y, fill_w, bar_h), fill_color)
				draw_rect(Rect2(bar_x, bar_y, fill_w, 1.6), Color(1, 1, 1, 0.22))
			draw_rect(Rect2(bar_x - 1.0, bar_y - 1.0, bar_w + 2.0, bar_h + 2.0), Color(0.45, 0.58, 0.78, 0.55), false, 1.0)
			if font != null:
				var alive := bool(unit.get("alive", false))
				var name_color := COLOR_TEXT if alive else Color(COLOR_MUTED, 0.7)
				if side == "enemies" and alive:
					name_color = Color("ffd4d4")
				var max_text_w := clampf(gap * 0.96, 32.0, 140.0)
				var fitted := fit_label_text(font, String(unit.get("name", "")), max_text_w, base_font_size)
				var text_w := max_text_w
				var text_x := clampf(feet.x - text_w * 0.5, 0.0, maxf(0.0, size.x - text_w))
				var text_y := clampf(feet.y + 13.0, 12.0, size.y - 4.0)
				_draw_text(font, Vector2(text_x, text_y), String(fitted.get("text", "")), text_w, int(fitted.get("size", base_font_size)), name_color)

func _draw_effects() -> void:
	for effect in _effects:
		var kind := String(effect.get("kind", ""))
		var t := float(effect.get("t", 0.0))
		var dur := float(effect.get("dur", 2.0))
		if kind != "banner" and dur > 0.0 and t >= dur:
			continue
		match kind:
			"aura":
				_draw_aura_effect(effect, t, dur)
			"ring":
				_draw_ring_effect(effect, t, dur)
			"slash":
				_draw_slash_effect(effect, t, dur)
			"projectile":
				_draw_projectile_effect(effect, t, dur)
			"focus":
				_draw_focus_effect(effect, t, dur)
			"floater":
				_draw_floater_effect(effect, t, dur)
			"banner":
				pass  # баннеры рисуются поверх (см. `_draw_banners`)

func _draw_aura_effect(effect: Dictionary, t: float, dur: float) -> void:
	if dur <= 0.0:
		return
	var side := "enemies" if String(effect.get("target_kind", "")) == "enemy" else "heroes"
	var index := int(effect.get("target_index", -1))
	var feet := _unit_feet(side, index)
	if feet == Vector2.ZERO and index < 0:
		return
	var sprite_size := _unit_sprite_size(side, index)
	if sprite_size.x <= 0.0:
		return
	var progress := clampf(t / dur, 0.0, 1.0)
	var center := Vector2(feet.x, feet.y - sprite_size.y * 0.45)
	var radius := sprite_size.y * (0.22 + 0.30 * progress)
	var color: Color = effect.get("color", COLOR_ACCENT)
	var alpha := (1.0 - progress) * 0.85
	draw_arc(center, radius, 0.0, TAU, 28, Color(color.r, color.g, color.b, alpha), 2.6)
	draw_arc(center, radius * 0.72, 0.0, TAU, 22, Color(color.r, color.g, color.b, alpha * 0.55), 1.6)

func _draw_ring_effect(effect: Dictionary, t: float, dur: float) -> void:
	if dur <= 0.0:
		return
	var side := "enemies" if String(effect.get("target_kind", "")) == "enemy" else "heroes"
	var index := int(effect.get("target_index", -1))
	var feet := _unit_feet(side, index)
	var sprite_size := _unit_sprite_size(side, index)
	if sprite_size.x <= 0.0:
		return
	var progress := clampf(t / dur, 0.0, 1.0)
	var center := Vector2(feet.x, feet.y - sprite_size.y * 0.12)
	var color: Color = effect.get("color", COLOR_ACCENT)
	var alpha := (1.0 - progress) * 0.8
	var radius_x := sprite_size.x * (0.45 + 0.35 * progress)
	var radius_y := sprite_size.y * (0.12 + 0.10 * progress)
	draw_set_transform(center, 0.0, Vector2(1.0, radius_y / maxf(1.0, radius_x)))
	draw_arc(Vector2.ZERO, radius_x, 0.0, TAU, 26, Color(color.r, color.g, color.b, alpha), 2.4)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_slash_effect(effect: Dictionary, t: float, dur: float) -> void:
	if dur <= 0.0:
		return
	var delay := float(effect.get("delay", 0.0))
	if t < delay:
		return
	var local_t := t - delay
	var local_dur := maxf(0.05, dur - delay)
	var progress := clampf(local_t / local_dur, 0.0, 1.0)
	var target_side := "enemies" if String(effect.get("target_kind", "")) == "enemy" else "heroes"
	var target_index := int(effect.get("target_index", -1))
	var target_feet := _unit_feet(target_side, target_index)
	var target_size := _unit_sprite_size(target_side, target_index)
	var center := target_feet
	if target_size.x > 0.0:
		center = Vector2(target_feet.x, target_feet.y - target_size.y * 0.52)
	else:
		var actor_side := "heroes" if String(effect.get("actor_kind", "")) == "hero" else "enemies"
		var actor_feet := _unit_feet(actor_side, int(effect.get("actor_index", -1)))
		center = actor_feet + Vector2(0, -34.0)
	var strength := float(effect.get("strength", 1.0))
	var color: Color = effect.get("color", COLOR_TEXT)
	var alpha := (1.0 - progress) * 0.95
	var radius := (16.0 + 14.0 * progress) * strength
	var start_angle := -1.35 + progress * 0.9
	var end_angle := 0.15 + progress * 0.9
	draw_arc(center, radius, start_angle, end_angle, 14, Color(color.r, color.g, color.b, alpha), 4.2 * strength)
	draw_arc(center - Vector2(2.0, 2.0), radius * 0.78, start_angle + 0.25, end_angle - 0.1, 12, Color(1, 1, 1, alpha * 0.75), 1.8)

func _draw_projectile_effect(effect: Dictionary, t: float, dur: float) -> void:
	if dur <= 0.0:
		return
	var progress := clampf(t / dur, 0.0, 1.0)
	var actor_feet := _unit_feet("heroes", int(effect.get("actor_index", -1)))
	var actor_size := _unit_sprite_size("heroes", int(effect.get("actor_index", -1)))
	var target_feet := _unit_feet("enemies", int(effect.get("target_index", -1)))
	var target_size := _unit_sprite_size("enemies", int(effect.get("target_index", -1)))
	if actor_size.x <= 0.0 or target_size.x <= 0.0:
		return
	var from_point := actor_feet + Vector2(actor_size.x * 0.25, -actor_size.y * 0.62)
	var to_point := target_feet + Vector2(-target_size.x * 0.1, -target_size.y * 0.5)
	var eased := progress * progress * (3.0 - 2.0 * progress)
	var pos := from_point.lerp(to_point, eased)
	var color: Color = effect.get("color", COLOR_ACCENT)
	var area := _safe_bool(effect.get("area", false), false)
	var radius := 8.0 if area else 5.5
	for trail in range(3):
		var trail_t := clampf(eased - 0.06 * (trail + 1), 0.0, 1.0)
		var trail_pos := from_point.lerp(to_point, trail_t)
		draw_circle(trail_pos, radius * (0.8 - trail * 0.18), Color(color.r, color.g, color.b, 0.35 - trail * 0.09))
	draw_circle(pos, radius, color)
	draw_circle(pos, radius * 0.48, Color(1, 1, 1, 0.95))
	if area:
		draw_arc(pos, radius * 1.8, 0.0, TAU, 18, Color(color.r, color.g, color.b, 0.55), 1.8)

func _draw_focus_effect(effect: Dictionary, t: float, dur: float) -> void:
	if dur <= 0.0:
		return
	var progress := clampf(t / dur, 0.0, 1.0)
	var pulse := 0.5 + 0.5 * sin(progress * PI * 4.0)
	var alpha := (1.0 - progress) * (0.55 + 0.35 * pulse)
	var only_index := int(effect.get("target_index", -1))
	for i in range(_enemies.size()):
		if not bool(_enemies[i].get("alive", false)):
			continue
		if only_index >= 0 and i != only_index:
			continue
		var feet := _unit_feet("enemies", i)
		var sprite_size := _unit_sprite_size("enemies", i)
		if sprite_size.x <= 0.0:
			continue
		var center := Vector2(feet.x, feet.y - sprite_size.y * 0.42)
		var radius := sprite_size.x * (0.55 + 0.08 * pulse)
		var color := Color(1.0, 0.72, 0.36, alpha)
		draw_arc(center, radius, 0.0, TAU, 22, color, 2.4)
		for corner in range(4):
			var angle := float(corner) * PI * 0.5 + PI * 0.25
			var p1 := center + Vector2(cos(angle), sin(angle)) * (radius + 2.0)
			var p2 := center + Vector2(cos(angle), sin(angle)) * (radius + 8.0)
			draw_line(p1, p2, color, 2.0)

func _draw_floater_effect(effect: Dictionary, t: float, dur: float) -> void:
	if dur <= 0.0:
		return
	var progress := clampf(t / dur, 0.0, 1.0)
	var side := "enemies" if String(effect.get("target_kind", "")) == "enemy" else "heroes"
	var index := int(effect.get("target_index", -1))
	var feet := _unit_feet(side, index)
	var sprite_size := _unit_sprite_size(side, index)
	if sprite_size.x <= 0.0:
		return
	var center_x := clampf(feet.x, 40.0, maxf(40.0, size.x - 40.0))
	var base_y := clampf(feet.y - sprite_size.y - 16.0, 22.0, size.y - 16.0)
	var pos_y := base_y - 22.0 * progress
	var font: Font = ThemeDB.fallback_font
	if font == null:
		return
	var color: Color = effect.get("color", COLOR_TEXT)
	var alpha := clampf(1.0 - progress * progress, 0.0, 1.0)
	var font_size := maxi(8, int(effect.get("font_size", 13)))
	var text := String(effect.get("text", ""))
	var width := 150.0
	_draw_text(font, Vector2(center_x - width * 0.5, pos_y), text, width, font_size, Color(color.r, color.g, color.b, alpha))

func _draw_floor_badge() -> void:
	var font: Font = ThemeDB.fallback_font
	var chip_w := 58.0
	var chip_h := 18.0
	var x := 8.0
	var y := 4.0
	draw_rect(Rect2(x, y, chip_w, chip_h), Color(0.04, 0.06, 0.11, 0.78))
	draw_rect(Rect2(x, y, chip_w, chip_h), Color(COLOR_ACCENT, 0.55), false, 1.0)
	if font != null:
		_draw_text(font, Vector2(x, y + 13.0), "ЭТАЖ %d" % _floor, chip_w, 10, COLOR_TEXT)

func _draw_empty_hint() -> void:
	if not _enemies.is_empty():
		return
	if _has_persistent_banner():
		return
	var font: Font = ThemeDB.fallback_font
	if font == null:
		return
	var text := "Противники появятся при начале боя"
	var width := minf(240.0, size.x * 0.46)
	var x := clampf(size.x * 0.72 - width * 0.5, 4.0, maxf(4.0, size.x - width - 4.0))
	var y := clampf(size.y * 0.52, 14.0, size.y - 8.0)
	_draw_text(font, Vector2(x, y), text, width, 11 if size.y >= 150.0 else 9, COLOR_MUTED)

func _draw_banners() -> void:
	for effect in _effects:
		if String(effect.get("kind", "")) != "banner":
			continue
		var persistent := bool(effect.get("persistent", false))
		var dur := float(effect.get("dur", 1.0))
		var t := float(effect.get("t", 0.0))
		var alpha := 1.0
		if not persistent and dur > 0.0:
			if t >= dur:
				continue
			var fade_in := clampf(t / 0.15, 0.0, 1.0)
			var fade_out := clampf((dur - t) / 0.25, 0.0, 1.0)
			alpha = minf(fade_in, fade_out)
		var font: Font = ThemeDB.fallback_font
		var banner_w := minf(maxf(200.0, size.x * 0.52), 320.0)
		var banner_h := 48.0 if persistent else 44.0
		var x := (size.x - banner_w) * 0.5
		var y := 14.0 if persistent else maxf(12.0, size.y * 0.12)
		var color: Color = effect.get("color", COLOR_ACCENT)
		draw_rect(Rect2(x, y, banner_w, banner_h), Color(0.03, 0.05, 0.10, 0.86 * alpha))
		draw_rect(Rect2(x, y, banner_w, banner_h), Color(color.r, color.g, color.b, 0.85 * alpha), false, 2.0)
		if font == null:
			continue
		var title := String(effect.get("text", ""))
		var title_size := 22 if persistent else 18
		_draw_text(font, Vector2(x, y + (29.0 if persistent else 27.0)), title, banner_w, title_size, Color(color.r, color.g, color.b, alpha))
		var subtitle := String(effect.get("subtitle", ""))
		if not subtitle.is_empty():
			_draw_text(font, Vector2(x, y + (43.0 if persistent else 39.0)), subtitle, banner_w, 10, Color(COLOR_MUTED, alpha))

func _has_persistent_banner() -> bool:
	for effect in _effects:
		if String(effect.get("kind", "")) == "banner" and bool(effect.get("persistent", false)):
			return true
	return false

func _draw_text(font: Font, pos: Vector2, text: String, width: float, font_size: int, color: Color) -> void:
	if font == null or text.is_empty():
		return
	var shadow := Color(0.02, 0.03, 0.06, color.a * 0.85)
	draw_string(font, pos + Vector2(1.0, 1.0), text, HORIZONTAL_ALIGNMENT_CENTER, width, font_size, shadow)
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, width, font_size, color)
