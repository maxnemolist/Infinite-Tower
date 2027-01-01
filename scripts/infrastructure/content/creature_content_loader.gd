extends RefCounted
## CreatureContentLoader — загрузчик и валидатор существ (этап 2B; docs/WORLD_EXPLORATION.md,
## docs/CONTENT_ARCHITECTURE.md §4). Слой: Infrastructure (Content System); данные читает
## только через ContentRegistry (пути от registry.base_dir).
##
## Структура существа: content/creatures/<creature_id>/creature.json + sprites/idle.png (48×48).
## Варианты/элита/босс описываются данными (variants[]), без копий кода на вид;
## общий движок ИИ существ подключается на этапе 6.
## Ошибки — структурированные словари {code, kind, id, file, field, message, hint}.

const SUPPORTED_SCHEMA_VERSION := 1
const SPRITE_SIZE := 48
const MAX_JSON_FILE_BYTES := 8 * 1024 * 1024
const ALLOWED_CREATURE_TYPES := ["construct", "guardian", "spirit", "beast", "undead", "elemental", "boss"]
const ALLOWED_ABILITY_TYPES := ["attack", "defend", "special", "passive"]
const ALLOWED_TARGETING := ["nearest", "weakest", "strongest", "random"]
const ALLOWED_ENGAGEMENT := ["melee", "ranged", "mixed"]
const ALLOWED_AGGRESSION := ["passive", "normal", "aggressive"]
const STAT_KEYS := ["hp", "attack", "defense", "speed"]
const MAX_TRAITS := 16
const MAX_ABILITIES := 16
const MAX_VARIANTS := 8

## Загружает нормализованную модель существа. Возвращает {ok, errors, model}.
func load_creature(registry, creature_id_value: String, opts: Dictionary = {}) -> Dictionary:
	var creature_id := creature_id_value.strip_edges()
	var check_files := bool(opts.get("check_files", true))
	var errors: Array = []
	if registry == null or not registry.has_method("get_entity"):
		errors.append(_err("bad_registry", "creatures", creature_id, "", "", "ContentRegistry недоступен", ""))
		return {"ok": false, "errors": errors, "model": {}}
	if creature_id.is_empty() or not registry.has("creatures", creature_id):
		errors.append(_err("unknown_ref", "creatures", creature_id, "", "id", "Существо 'creatures/%s' не найдено в индексе creatures" % creature_id, "Добавьте запись в content/creatures/index.json"))
		return {"ok": false, "errors": errors, "model": {}}
	var errors_before: int = (registry.errors() as Array).size() if registry.has_method("errors") else 0
	var entity: Dictionary = registry.get_entity("creatures", creature_id)
	if entity.is_empty():
		if registry.has_method("errors"):
			var all_errors: Array = registry.errors()
			for index in range(errors_before, all_errors.size()):
				if typeof(all_errors[index]) == TYPE_DICTIONARY:
					errors.append((all_errors[index] as Dictionary).duplicate(true))
		if errors.is_empty():
			errors.append(_err("file_not_found", "creatures", creature_id, str(registry.base_dir).path_join("creatures").path_join(creature_id).path_join("creature.json"), "", "Не удалось прочитать creature.json для '%s'" % creature_id, "Проверьте файл и индекс creatures"))
		return {"ok": false, "errors": errors, "model": {}}
	var base_dir := String(registry.base_dir).trim_suffix("/")
	var file := base_dir.path_join("creatures").path_join(creature_id).path_join("creature.json")
	var result := _build_creature(base_dir, creature_id, file, entity, check_files)
	return {"ok": bool(result["ok"]), "errors": result["errors"], "model": result["model"]}

## Валидатор вида "creatures" для ContentRegistry.validate_all().
func validate_creature_entity(registry, _kind: String, id: String, entity: Dictionary) -> Array:
	var base_dir := String(registry.base_dir).trim_suffix("/")
	var file := base_dir.path_join("creatures").path_join(id).path_join("creature.json")
	return _build_creature(base_dir, id, file, entity, true)["errors"]

## Полная проверка всех существ (CLI/тесты).
func validate_creatures(registry) -> Array:
	var errors: Array = []
	if registry == null:
		return errors
	for raw_id in registry.list_ids("creatures"):
		var creature_id := String(raw_id)
		var entity: Dictionary = registry.get_entity("creatures", creature_id)
		if entity.is_empty():
			errors.append(_err("file_not_found", "creatures", creature_id, "", "", "Не удалось прочитать существо '%s'" % creature_id, ""))
			continue
		errors.append_array(validate_creature_entity(registry, "creatures", creature_id, entity))
	return errors

func _build_creature(base_dir: String, creature_id: String, file: String, raw: Dictionary, check_files: bool) -> Dictionary:
	var errors: Array = []
	_check_schema(raw, creature_id, file, errors)
	if _text(raw, "id", "").strip_edges() != creature_id:
		errors.append(_err("bad_id", "creatures", creature_id, file, "id", "id creature.json '%s' не совпадает с '%s'" % [_text(raw, "id", ""), creature_id], ""))
	_require_text(raw, "name", creature_id, file, "name", errors)
	_require_text(raw, "description", creature_id, file, "description", errors)
	var creature_type := _text(raw, "type", "").strip_edges()
	if not ALLOWED_CREATURE_TYPES.has(creature_type):
		errors.append(_err("bad_type", "creatures", creature_id, file, "type", "Недопустимый type существа '%s' (ожидается %s)" % [creature_type, str(ALLOWED_CREATURE_TYPES)], ""))
	_require_text(raw, "origin", creature_id, file, "origin", errors)
	var level := int(_num(raw.get("level", 0), 0.0))
	if level < 1 or level > 99:
		errors.append(_err("bad_value", "creatures", creature_id, file, "level", "level существа должен быть в диапазоне 1..99", ""))
	var stats := _dict(raw.get("stats", null))
	var normalized_stats := {}
	if stats.is_empty():
		errors.append(_err("missing_field", "creatures", creature_id, file, "stats", "Не описан блок stats", "Укажите hp, attack, defense, speed"))
	else:
		for stat_key in STAT_KEYS:
			if not stats.has(stat_key):
				errors.append(_err("missing_field", "creatures", creature_id, file, "stats.%s" % stat_key, "В stats отсутствует '%s'" % stat_key, ""))
				continue
			var value: Variant = stats.get(stat_key)
			if not _is_number_value(value):
				errors.append(_err("bad_type", "creatures", creature_id, file, "stats.%s" % stat_key, "stats.%s должен быть числом" % stat_key, ""))
				continue
			var number := int(_num(value, 0.0))
			if float(int(number)) != _num(value, 0.0):
				errors.append(_err("bad_value", "creatures", creature_id, file, "stats.%s" % stat_key, "stats.%s должен быть целым" % stat_key, ""))
				continue
			var max_allowed := 99999 if stat_key == "hp" else 999
			var min_allowed := 1 if stat_key == "hp" else 0
			if number < min_allowed or number > max_allowed:
				errors.append(_err("bad_value", "creatures", creature_id, file, "stats.%s" % stat_key, "stats.%s вне диапазона %d..%d" % [stat_key, min_allowed, max_allowed], ""))
				continue
			normalized_stats[stat_key] = number
		for raw_key in stats.keys():
			if not STAT_KEYS.has(String(raw_key)):
				errors.append(_err("unsupported_field", "creatures", creature_id, file, "stats.%s" % String(raw_key), "Неподдерживаемая характеристика '%s'" % String(raw_key), ""))
	var traits: Array = []
	if raw.has("traits"):
		if typeof(raw.get("traits")) != TYPE_ARRAY:
			errors.append(_err("bad_type", "creatures", creature_id, file, "traits", "traits должен быть массивом строк", ""))
		else:
			for index in range((raw.get("traits") as Array).size()):
				var trait_value: Variant = (raw.get("traits") as Array)[index]
				if typeof(trait_value) != TYPE_STRING or not _is_slug(String(trait_value)):
					errors.append(_err("bad_value", "creatures", creature_id, file, "traits[%d]" % index, "Черта должна быть slug-строкой [a-z0-9_]", ""))
					continue
				if traits.has(String(trait_value)):
					errors.append(_err("duplicate_id", "creatures", creature_id, file, "traits[%d]" % index, "Черта '%s' указана дважды" % String(trait_value), ""))
					continue
				traits.append(String(trait_value))
			if traits.size() > MAX_TRAITS:
				errors.append(_err("bad_value", "creatures", creature_id, file, "traits", "Слишком много черт (максимум %d)" % MAX_TRAITS, ""))
	var abilities: Array = []
	var raw_abilities: Variant = raw.get("abilities", [])
	if typeof(raw_abilities) != TYPE_ARRAY:
		errors.append(_err("bad_type", "creatures", creature_id, file, "abilities", "abilities должен быть массивом", ""))
	else:
		if (raw_abilities as Array).size() > MAX_ABILITIES:
			errors.append(_err("bad_value", "creatures", creature_id, file, "abilities", "Слишком много способностей (максимум %d)" % MAX_ABILITIES, ""))
		var seen_ability_ids := {}
		for index in range((raw_abilities as Array).size()):
			var ability_raw: Variant = (raw_abilities as Array)[index]
			var field := "abilities[%d]" % index
			if typeof(ability_raw) != TYPE_DICTIONARY:
				errors.append(_err("bad_type", "creatures", creature_id, file, field, "Способность должна быть объектом", ""))
				continue
			var ability: Dictionary = ability_raw
			var ability_id := _text(ability, "id", "").strip_edges()
			if not _is_slug(ability_id):
				errors.append(_err("bad_id", "creatures", creature_id, file, "%s.id" % field, "Некорректный id способности '%s'" % ability_id, ""))
				continue
			if seen_ability_ids.has(ability_id):
				errors.append(_err("duplicate_id", "creatures", creature_id, file, "%s.id" % field, "Способность '%s' указана дважды" % ability_id, ""))
				continue
			seen_ability_ids[ability_id] = true
			var ability_name := _text(ability, "name", "").strip_edges()
			if ability_name.is_empty():
				errors.append(_err("missing_field", "creatures", creature_id, file, "%s.name" % field, "У способности нет name", ""))
			var ability_desc := _text(ability, "description", "").strip_edges()
			if ability_desc.is_empty():
				errors.append(_err("missing_field", "creatures", creature_id, file, "%s.description" % field, "У способности нет description", ""))
			var ability_type := _text(ability, "type", "").strip_edges()
			if not ALLOWED_ABILITY_TYPES.has(ability_type):
				errors.append(_err("bad_type", "creatures", creature_id, file, "%s.type" % field, "Недопустимый тип способности '%s'" % ability_type, ""))
			abilities.append({"id": ability_id, "name": ability_name, "description": ability_desc, "type": ability_type})
	var preferences := _dict(raw.get("tactical_preferences", null))
	var normalized_prefs := {"targeting": "nearest", "engagement": "melee", "aggression": "normal"}
	if preferences.is_empty():
		errors.append(_err("missing_field", "creatures", creature_id, file, "tactical_preferences", "Не описан блок tactical_preferences", ""))
	else:
		var targeting := "nearest"
		if preferences.has("targeting"):
			if typeof(preferences.get("targeting")) != TYPE_STRING:
				errors.append(_err("bad_type", "creatures", creature_id, file, "tactical_preferences.targeting", "targeting должен быть строкой", ""))
			else:
				targeting = String(preferences.get("targeting")).strip_edges()
				if not ALLOWED_TARGETING.has(targeting):
					errors.append(_err("bad_type", "creatures", creature_id, file, "tactical_preferences.targeting", "Недопустимый targeting '%s'" % targeting, ""))
		var engagement := "melee"
		if preferences.has("engagement"):
			if typeof(preferences.get("engagement")) != TYPE_STRING:
				errors.append(_err("bad_type", "creatures", creature_id, file, "tactical_preferences.engagement", "engagement должен быть строкой", ""))
			else:
				engagement = String(preferences.get("engagement")).strip_edges()
				if not ALLOWED_ENGAGEMENT.has(engagement):
					errors.append(_err("bad_type", "creatures", creature_id, file, "tactical_preferences.engagement", "Недопустимый engagement '%s'" % engagement, ""))
		var aggression := "normal"
		if preferences.has("aggression"):
			if typeof(preferences.get("aggression")) != TYPE_STRING:
				errors.append(_err("bad_type", "creatures", creature_id, file, "tactical_preferences.aggression", "aggression должен быть строкой", ""))
			else:
				aggression = String(preferences.get("aggression")).strip_edges()
				if not ALLOWED_AGGRESSION.has(aggression):
					errors.append(_err("bad_type", "creatures", creature_id, file, "tactical_preferences.aggression", "Недопустимый aggression '%s'" % aggression, ""))
		normalized_prefs = {"targeting": targeting, "engagement": engagement, "aggression": aggression}
		for raw_key in preferences.keys():
			if not ["targeting", "engagement", "aggression"].has(String(raw_key)):
				errors.append(_err("unsupported_field", "creatures", creature_id, file, "tactical_preferences.%s" % String(raw_key), "Неподдерживаемое поле tactical_preferences.%s" % String(raw_key), ""))
	var behavior := _dict(raw.get("behavior", {}))
	var normalized_behavior := {"patrol": false, "aggro_radius_px": 96, "idle_behavior": ""}
	if not behavior.is_empty():
		if behavior.has("patrol") and typeof(behavior.get("patrol")) != TYPE_BOOL:
			errors.append(_err("bad_type", "creatures", creature_id, file, "behavior.patrol", "behavior.patrol должен быть bool", ""))
		var aggro := 96
		if behavior.has("aggro_radius_px"):
			if not _is_number_value(behavior.get("aggro_radius_px")):
				errors.append(_err("bad_type", "creatures", creature_id, file, "behavior.aggro_radius_px", "aggro_radius_px должен быть числом", ""))
			else:
				var raw_aggro := _num(behavior.get("aggro_radius_px"), 96.0)
				if float(int(raw_aggro)) != raw_aggro:
					errors.append(_err("bad_value", "creatures", creature_id, file, "behavior.aggro_radius_px", "aggro_radius_px должен быть целым", ""))
				aggro = int(raw_aggro)
				if aggro < 0 or aggro > 640:
					errors.append(_err("bad_value", "creatures", creature_id, file, "behavior.aggro_radius_px", "aggro_radius_px должен быть в диапазоне 0..640", ""))
		var idle_behavior := ""
		if behavior.has("idle_behavior"):
			if typeof(behavior.get("idle_behavior")) != TYPE_STRING:
				errors.append(_err("bad_type", "creatures", creature_id, file, "behavior.idle_behavior", "idle_behavior должен быть строкой", ""))
			else:
				idle_behavior = String(behavior.get("idle_behavior"))
		normalized_behavior = {
			"patrol": _bool_field(behavior, "patrol", false),
			"aggro_radius_px": aggro,
			"idle_behavior": idle_behavior,
		}
		for raw_key in behavior.keys():
			if not ["patrol", "aggro_radius_px", "idle_behavior"].has(String(raw_key)):
				errors.append(_err("unsupported_field", "creatures", creature_id, file, "behavior.%s" % String(raw_key), "Неподдерживаемое поле behavior.%s" % String(raw_key), ""))
	var visuals := _dict(raw.get("visuals", null))
	var sprite_path := ""
	var frame_size := {"width": SPRITE_SIZE, "height": SPRITE_SIZE}
	var anchor := {"x": 24, "y": 46}
	if visuals.is_empty():
		errors.append(_err("missing_field", "creatures", creature_id, file, "visuals", "Не описан блок visuals", "Укажите sprite, frame_size, anchor"))
	else:
		var sprite_rel := _text(visuals, "sprite", "").strip_edges()
		if sprite_rel.is_empty() or not _safe_rel(sprite_rel):
			errors.append(_err("bad_ref", "creatures", creature_id, file, "visuals.sprite", "Некорректный путь спрайта '%s'" % sprite_rel, "Относительный путь от content/creatures/<id>/"))
		else:
			sprite_path = base_dir.path_join("creatures").path_join(creature_id).path_join(sprite_rel)
			if check_files:
				if not FileAccess.file_exists(sprite_path):
					errors.append(_err("file_not_found", "creatures", creature_id, sprite_path, "visuals.sprite", "PNG спрайта существа не найден: %s" % sprite_rel, "Запустите tools/build_world_assets.gd"))
				else:
					var png := _decode_png(sprite_path, creature_id, errors)
					if png != null and (png.get_width() != SPRITE_SIZE or png.get_height() != SPRITE_SIZE):
						errors.append(_err("bad_value", "creatures", creature_id, sprite_path, "visuals.sprite", "Спрайт существа должен быть %dx%d (получено %dx%d)" % [SPRITE_SIZE, SPRITE_SIZE, png.get_width(), png.get_height()], ""))
		var raw_frame: Variant = visuals.get("frame_size", null)
		if typeof(raw_frame) == TYPE_DICTIONARY:
			frame_size = {"width": int(_num((raw_frame as Dictionary).get("width", 0), 0.0)), "height": int(_num((raw_frame as Dictionary).get("height", 0), 0.0))}
			if int(frame_size["width"]) != SPRITE_SIZE or int(frame_size["height"]) != SPRITE_SIZE:
				errors.append(_err("bad_value", "creatures", creature_id, file, "visuals.frame_size", "frame_size должен быть %dx%d" % [SPRITE_SIZE, SPRITE_SIZE], ""))
		elif visuals.has("frame_size"):
			errors.append(_err("bad_type", "creatures", creature_id, file, "visuals.frame_size", "frame_size должен быть объектом {width, height}", ""))
		var raw_anchor: Variant = visuals.get("anchor", null)
		if typeof(raw_anchor) == TYPE_DICTIONARY:
			var anchor_x := int(_num((raw_anchor as Dictionary).get("x", -1), -1.0))
			var anchor_y := int(_num((raw_anchor as Dictionary).get("y", -1), -1.0))
			if anchor_x < 0 or anchor_y < 0 or anchor_x > SPRITE_SIZE or anchor_y > SPRITE_SIZE:
				errors.append(_err("bad_value", "creatures", creature_id, file, "visuals.anchor", "anchor должен быть в пределах кадра %dx%d" % [SPRITE_SIZE, SPRITE_SIZE], ""))
			else:
				anchor = {"x": anchor_x, "y": anchor_y}
		elif visuals.has("anchor"):
			errors.append(_err("bad_type", "creatures", creature_id, file, "visuals.anchor", "anchor должен быть объектом {x, y}", ""))
	var sounds := _dict(raw.get("sounds", {}))
	var normalized_sounds := {}
	for raw_key in sounds.keys():
		var sound_key := String(raw_key)
		var sound_value: Variant = sounds[raw_key]
		if sound_value == null:
			normalized_sounds[sound_key] = null
		elif typeof(sound_value) == TYPE_STRING and _safe_rel(String(sound_value)):
			normalized_sounds[sound_key] = String(sound_value)
		else:
			errors.append(_err("bad_ref", "creatures", creature_id, file, "sounds.%s" % sound_key, "Звук должен быть null или относительным путём", ""))
	var variants: Array = []
	var raw_variants: Variant = raw.get("variants", [])
	if typeof(raw_variants) != TYPE_ARRAY:
		errors.append(_err("bad_type", "creatures", creature_id, file, "variants", "variants должен быть массивом", ""))
	else:
		if (raw_variants as Array).size() > MAX_VARIANTS:
			errors.append(_err("bad_value", "creatures", creature_id, file, "variants", "Слишком много вариантов (максимум %d)" % MAX_VARIANTS, ""))
		var seen_variant_ids := {}
		for index in range((raw_variants as Array).size()):
			var variant_raw: Variant = (raw_variants as Array)[index]
			var field := "variants[%d]" % index
			if typeof(variant_raw) != TYPE_DICTIONARY:
				errors.append(_err("bad_type", "creatures", creature_id, file, field, "Вариант должен быть объектом", ""))
				continue
			var variant: Dictionary = variant_raw
			var variant_id := _text(variant, "id", "").strip_edges()
			if not _is_slug(variant_id):
				errors.append(_err("bad_id", "creatures", creature_id, file, "%s.id" % field, "Некорректный id варианта '%s'" % variant_id, ""))
				continue
			if seen_variant_ids.has(variant_id):
				errors.append(_err("duplicate_id", "creatures", creature_id, file, "%s.id" % field, "Вариант '%s' указан дважды" % variant_id, ""))
				continue
			seen_variant_ids[variant_id] = true
			var variant_name := _text(variant, "name", "").strip_edges()
			if variant_name.is_empty():
				errors.append(_err("missing_field", "creatures", creature_id, file, "%s.name" % field, "У варианта нет name", ""))
			var variant_level := level
			if variant.has("level"):
				if not _is_number_value(variant.get("level")):
					errors.append(_err("bad_type", "creatures", creature_id, file, "%s.level" % field, "level варианта должен быть числом", ""))
				else:
					var raw_variant_level := _num(variant.get("level"), float(level))
					if float(int(raw_variant_level)) != raw_variant_level:
						errors.append(_err("bad_value", "creatures", creature_id, file, "%s.level" % field, "level варианта должен быть целым", ""))
					variant_level = int(raw_variant_level)
					if variant_level < 1 or variant_level > 99:
						errors.append(_err("bad_value", "creatures", creature_id, file, "%s.level" % field, "level варианта должен быть в диапазоне 1..99", ""))
			var multiplier := 1.0
			if variant.has("stat_multiplier"):
				if not _is_number_value(variant.get("stat_multiplier")):
					errors.append(_err("bad_type", "creatures", creature_id, file, "%s.stat_multiplier" % field, "stat_multiplier должен быть числом", ""))
				else:
					multiplier = float(_num(variant.get("stat_multiplier"), 1.0))
					if multiplier < 0.25 or multiplier > 5.0:
						errors.append(_err("bad_value", "creatures", creature_id, file, "%s.stat_multiplier" % field, "stat_multiplier должен быть в диапазоне 0.25..5.0", ""))
			var variant_flags: Array = []
			if variant.has("flags"):
				if typeof(variant.get("flags")) != TYPE_ARRAY:
					errors.append(_err("bad_type", "creatures", creature_id, file, "%s.flags" % field, "flags варианта должен быть массивом", ""))
				else:
					for flag_raw in (variant.get("flags") as Array):
						if typeof(flag_raw) != TYPE_STRING or not _is_slug(String(flag_raw)):
							errors.append(_err("bad_value", "creatures", creature_id, file, "%s.flags" % field, "Флаг варианта должен быть slug-строкой", ""))
							continue
						variant_flags.append(String(flag_raw))
			for bool_key in ["is_elite", "is_boss"]:
				if variant.has(bool_key) and typeof(variant.get(bool_key)) != TYPE_BOOL:
					errors.append(_err("bad_type", "creatures", creature_id, file, "%s.%s" % [field, bool_key], "%s должен быть bool" % bool_key, ""))
			variants.append({
				"id": variant_id,
				"name": variant_name,
				"level": variant_level,
				"stat_multiplier": multiplier,
				"is_elite": _bool_field(variant, "is_elite", false),
				"is_boss": _bool_field(variant, "is_boss", false),
				"flags": variant_flags,
			})
	var rpg_ref := ""
	if raw.has("rpg_ref") and raw.get("rpg_ref") != null:
		if typeof(raw.get("rpg_ref")) != TYPE_STRING:
			errors.append(_err("bad_type", "creatures", creature_id, file, "rpg_ref", "rpg_ref должен быть строкой или null", ""))
		else:
			rpg_ref = String(raw.get("rpg_ref")).strip_edges()
			var parts := rpg_ref.split("/", true)
			if not rpg_ref.is_empty() and (not _safe_rel(rpg_ref) or parts.size() != 2 or not _is_slug(String(parts[1]))):
				errors.append(_err("bad_ref", "creatures", creature_id, file, "rpg_ref", "Некорректная ссылка rpg_ref '%s'" % rpg_ref, "Формат: <kind>/<id>"))
	if not errors.is_empty():
		return {"ok": false, "errors": errors, "model": {}}
	return {"ok": true, "errors": [], "model": {
		"kind": "creature",
		"id": creature_id,
		"ref": "creatures/%s" % creature_id,
		"name": _text(raw, "name", ""),
		"description": _text(raw, "description", ""),
		"type": creature_type,
		"origin": _text(raw, "origin", ""),
		"level": level,
		"stats": normalized_stats,
		"traits": traits,
		"abilities": abilities,
		"tactical_preferences": normalized_prefs,
		"behavior": normalized_behavior,
		"visuals": {"sprite_path": sprite_path, "frame_size": frame_size, "anchor": anchor},
		"sounds": normalized_sounds,
		"variants": variants,
		"rpg_ref": rpg_ref,
	}}

func _decode_png(path: String, creature_id: String, errors: Array) -> Image:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() < 24:
		errors.append(_err("bad_asset", "creatures", creature_id, path, "visuals.sprite", "Файл слишком мал для PNG: %s" % path, ""))
		return null
	var signature := [137, 80, 78, 71, 13, 10, 26, 10]
	for i in range(8):
		if int(bytes[i]) != int(signature[i]):
			errors.append(_err("bad_asset", "creatures", creature_id, path, "visuals.sprite", "Некорректная сигнатура PNG: %s" % path, "Перегенерируйте ассеты tools/build_world_assets.gd"))
			return null
	var image := Image.new()
	if image.load_png_from_buffer(bytes) != OK or image.get_width() <= 0 or image.get_height() <= 0:
		errors.append(_err("bad_asset", "creatures", creature_id, path, "visuals.sprite", "PNG не декодируется (повреждён): %s" % path, "Перегенерируйте ассеты tools/build_world_assets.gd"))
		return null
	return image

func _check_schema(source: Dictionary, creature_id: String, file: String, errors: Array) -> void:
	if not source.has("schema_version"):
		errors.append(_err("missing_field", "creatures", creature_id, file, "schema_version", "Отсутствует schema_version", "Укажите %d" % SUPPORTED_SCHEMA_VERSION))
		return
	var value: Variant = source["schema_version"]
	if not _is_number_value(value) or float(int(_num(value, -1.0))) != _num(value, -1.0):
		errors.append(_err("bad_type", "creatures", creature_id, file, "schema_version", "schema_version должен быть целым числом", ""))
		return
	if int(_num(value, 0.0)) != SUPPORTED_SCHEMA_VERSION:
		errors.append(_err("schema_version_unsupported", "creatures", creature_id, file, "schema_version", "Неподдерживаемая schema_version %d" % int(_num(value, 0.0)), "Поддерживается версия %d" % SUPPORTED_SCHEMA_VERSION))

func _require_text(source: Dictionary, key: String, creature_id: String, file: String, field: String, errors: Array) -> void:
	if typeof(source.get(key, null)) != TYPE_STRING or String(source.get(key, "")).strip_edges().is_empty():
		errors.append(_err("missing_field", "creatures", creature_id, file, field, "Отсутствует обязательное непустое поле '%s'" % field, ""))

func _text(source: Dictionary, key: String, fallback: String = "") -> String:
	if not source.has(key):
		return fallback
	var value: Variant = source[key]
	if typeof(value) == TYPE_STRING:
		return value
	return fallback

func _bool_field(source: Dictionary, key: String, fallback: bool) -> bool:
	if not source.has(key):
		return fallback
	var value: Variant = source[key]
	if typeof(value) == TYPE_BOOL:
		return bool(value)
	return fallback

func _dict(value: Variant) -> Dictionary:
	if typeof(value) == TYPE_DICTIONARY:
		return value
	return {}

func _is_number_value(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT and is_finite(float(value)):
		return true
	return false

func _num(value: Variant, fallback: float) -> float:
	if typeof(value) == TYPE_INT:
		return float(value)
	if typeof(value) == TYPE_FLOAT and is_finite(float(value)):
		return float(value)
	return fallback

func _safe_rel(value: String) -> bool:
	if value.is_empty() or value.length() > 256:
		return false
	if value.begins_with("/") or value.begins_with(".") or value.contains("..") or value.contains("\\") or value.contains(":") or value.contains("//"):
		return false
	for part in value.split("/", true):
		if part.is_empty() or part.begins_with(".") or part.ends_with("."):
			return false
	return true

func _is_slug(value: String) -> bool:
	if value.is_empty() or value.length() > 64:
		return false
	for index in range(value.length()):
		var code := value.unicode_at(index)
		var is_lower := code >= 97 and code <= 122
		var is_digit := code >= 48 and code <= 57
		if not is_lower and not is_digit and code != 95:
			return false
	return true

func _err(code: String, kind: String, id: String, file: String, field: String, message: String, hint: String) -> Dictionary:
	return {"code": code, "kind": kind, "id": id, "file": file, "field": field, "message": message, "hint": hint}
