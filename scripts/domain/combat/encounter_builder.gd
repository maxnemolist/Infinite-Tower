extends RefCounted
## EncounterBuilder (этап 4 директивы V2): детерминированная сборка боевого
## состава встречи из контента этажа (`encounters/<id>.json`) и существ
## (`content/creatures/<id>/creature.json`, варианты/элита/боссы данными).
##
## Слой Domain: чистые функции над уже загруженными моделями (FloorContentLoader
## / CreatureContentLoader), без Node/UI/файлов/времени/RNG. Одинаковый вход
## (модель встречи + модели существ + world_seed + attempt) даёт одинаковый
## EncounterRequest и одинаковый roster врагов.
##
## Формула характеристик существа (документирована в docs/ENCOUNTER_COMBAT_LINK.md):
##   mult = variant.stat_multiplier (по умолчанию 1.0, < 0.1 → 0.1)
##   level = entry.level → variant.level → creature.level
##   delta = max(0, level - creature.level)
##   hp      = max(1, round(stats.hp * mult) + delta * LEVEL_HP_BONUS)
##   attack  = max(1, round(stats.attack * mult) + delta * LEVEL_ATTACK_BONUS)
##   defense = max(0, round(stats.defense * mult) + delta * LEVEL_DEFENSE_BONUS)
##   speed   = max(0, round(stats.speed * mult))
## Вариант меняет имя/уровень/статы/флаги/элитность/боссовость, но не создаёт
## копию кода существа.

const Contracts = preload("res://scripts/domain/combat/encounter_contracts.gd")

const DEFAULT_WORLD_SEED := 20260101
const LEVEL_HP_BONUS := 6
const LEVEL_ATTACK_BONUS := 1
const LEVEL_DEFENSE_BONUS := 0
const MAX_ENEMIES_PER_ENCOUNTER := 12
const DEFAULT_SEED_SALT := ""

## Собирает EncounterRequest из нормализованной модели встречи и моделей существ.
## options: encounter_ref, floor_id, encounter_id, location_ref, room_ref, trigger_id,
## source, party (id героев), leader_id, world_seed, attempt, seed_salt, title,
## flags, modifiers, context.
## Возвращает {ok, request, errors:[{code, message}]}.
func build_request(encounter_model: Dictionary, creature_models: Dictionary, options: Dictionary) -> Dictionary:
	if typeof(encounter_model) != TYPE_DICTIONARY or (encounter_model as Dictionary).is_empty():
		return _fail("missing_encounter", "Модель встречи недоступна.")
	var roster_result := build_enemy_roster(encounter_model, creature_models)
	if not bool(roster_result.get("ok", false)):
		return {"ok": false, "request": {}, "errors": roster_result.get("errors", [])}
	var encounter_id := String(options.get("encounter_id", encounter_model.get("id", ""))).strip_edges()
	var floor_id := String(options.get("floor_id", "")).strip_edges()
	if floor_id.is_empty():
		floor_id = _floor_id_from_ref(String(options.get("encounter_ref", encounter_model.get("ref", ""))))
	var encounter_ref := String(options.get("encounter_ref", encounter_model.get("ref", ""))).strip_edges()
	if encounter_ref.is_empty() and not floor_id.is_empty() and not encounter_id.is_empty():
		encounter_ref = "floors/%s/encounters/%s" % [floor_id, encounter_id]
	if encounter_ref.is_empty():
		return _fail("missing_ref", "Не указана ссылка встречи.")
	var attempt := maxi(1, int(options.get("attempt", 1)))
	var world_seed := int(options.get("world_seed", DEFAULT_WORLD_SEED))
	var seed_salt := String(options.get("seed_salt", encounter_model.get("seed_salt", ""))).strip_edges()
	var seed_value := int(options.get("seed", 0))
	if seed_value <= 0:
		# Чистый domain-fallback (без зависимости от infrastructure SeedPolicy):
		# та же формула FNV-1a, что SeedPolicy.encounter_seed_for; приложение
		# обычно передаёт уже посчитанный `seed` в options.
		seed_value = _domain_seed(world_seed, encounter_ref, seed_salt, attempt)
	var level := maxi(1, int(encounter_model.get("level", 1)))
	var party: Array = []
	if typeof(options.get("party", [])) == TYPE_ARRAY:
		for hero_id in (options.get("party", []) as Array):
			var text := String(hero_id).strip_edges()
			if not text.is_empty() and not party.has(text):
				party.append(text)
	var leader_id := String(options.get("leader_id", "")).strip_edges()
	if leader_id.is_empty() and not party.is_empty():
		leader_id = String(party[0])
	var context: Dictionary = {}
	if typeof(options.get("context", null)) == TYPE_DICTIONARY:
		context = (options.get("context", {}) as Dictionary).duplicate(true)
	if not context.has("floor"):
		context["floor"] = floor_id
	if not context.has("guild_day") and options.has("guild_day"):
		context["guild_day"] = maxi(0, int(options.get("guild_day", 0)))
	var request := Contracts.make_request({
		"request_id": "enc_%s_%s_a%d" % [floor_id if not floor_id.is_empty() else "floor", encounter_id, attempt],
		"encounter_ref": encounter_ref,
		"encounter_id": encounter_id if not encounter_id.is_empty() else encounter_ref.get_file(),
		"floor_id": floor_id,
		"title": String(options.get("title", encounter_model.get("title", ""))),
		"level": level,
		"location_ref": String(options.get("location_ref", ("floors/%s" % floor_id) if not floor_id.is_empty() else "")),
		"room_ref": String(options.get("room_ref", "")),
		"trigger_id": String(options.get("trigger_id", "")),
		"source": String(options.get("source", "trigger")),
		"party": party,
		"leader_id": leader_id,
		"seed": seed_value,
		"world_seed": world_seed,
		"seed_salt": seed_salt,
		"attempt": attempt,
		"flags": options.get("flags", {}),
		"modifiers": options.get("modifiers", {}),
		"context": context,
		"enemies": roster_result.get("enemies", []),
	})
	return {"ok": true, "request": request, "errors": []}

## Строит roster врагов из waves[].entries[]. Возвращает {ok, enemies, errors}.
func build_enemy_roster(encounter_model: Dictionary, creature_models: Dictionary) -> Dictionary:
	var enemies: Array = []
	var errors: Array = []
	if typeof(encounter_model) != TYPE_DICTIONARY:
		return {"ok": false, "enemies": [], "errors": [{"code": "missing_encounter", "message": "Модель встречи недоступна."}]}
	var waves: Variant = encounter_model.get("waves", [])
	if typeof(waves) != TYPE_ARRAY or (waves as Array).is_empty():
		return {"ok": false, "enemies": [], "errors": [{"code": "empty_waves", "message": "Во встрече нет волн противников."}]}
	var models := creature_models if typeof(creature_models) == TYPE_DICTIONARY else {}
	for wave_index in range((waves as Array).size()):
		var raw_wave: Variant = (waves as Array)[wave_index]
		if typeof(raw_wave) != TYPE_DICTIONARY:
			errors.append({"code": "bad_wave", "message": "Волна %d не является объектом." % wave_index})
			continue
		var entries: Variant = (raw_wave as Dictionary).get("entries", [])
		if typeof(entries) != TYPE_ARRAY:
			errors.append({"code": "bad_entries", "message": "Волна %d без entries[]." % wave_index})
			continue
		for entry_index in range((entries as Array).size()):
			var raw_entry: Variant = (entries as Array)[entry_index]
			if typeof(raw_entry) != TYPE_DICTIONARY:
				errors.append({"code": "bad_entry", "message": "Запись %d/%d не является объектом." % [wave_index, entry_index]})
				continue
			var entry: Dictionary = raw_entry
			var creature_ref := String(entry.get("creature_ref", "")).strip_edges()
			var creature_id := creature_ref.get_file()
			if creature_id.is_empty():
				errors.append({"code": "missing_creature_ref", "message": "Запись %d/%d без creature_ref." % [wave_index, entry_index]})
				continue
			var creature_model: Variant = models.get(creature_id, null)
			if typeof(creature_model) != TYPE_DICTIONARY or (creature_model as Dictionary).is_empty():
				errors.append({"code": "unknown_creature", "message": "Существо '%s' не найдено в контенте." % creature_id})
				continue
			var count := int(entry.get("count", 1))
			if count < 1 or count > MAX_ENEMIES_PER_ENCOUNTER:
				errors.append({"code": "bad_count", "message": "Некорректное количество существ '%s': %d." % [creature_id, count]})
				continue
			if enemies.size() + count > MAX_ENEMIES_PER_ENCOUNTER:
				errors.append({"code": "too_many_enemies", "message": "Слишком много противников во встрече (максимум %d)." % MAX_ENEMIES_PER_ENCOUNTER})
				continue
			var variant_id := String(entry.get("variant", "")).strip_edges()
			var variant: Dictionary = _find_variant(creature_model, variant_id)
			if not variant_id.is_empty() and variant.is_empty():
				errors.append({"code": "unknown_variant", "message": "Вариант '%s' существа '%s' не найден." % [variant_id, creature_id]})
				continue
			var entry_level := 0
			if entry.has("level") and typeof(entry.get("level")) in [TYPE_INT, TYPE_FLOAT]:
				entry_level = maxi(1, int(entry.get("level", 0)))
			for _i in range(count):
				var enemy_id := "e%d" % enemies.size()
				enemies.append(_build_enemy(enemy_id, creature_model, variant, variant_id, entry_level, wave_index))
	if not errors.is_empty():
		return {"ok": false, "enemies": [], "errors": errors}
	if enemies.is_empty():
		return {"ok": false, "enemies": [], "errors": [{"code": "empty_roster", "message": "Встреча не содержит противников."}]}
	return {"ok": true, "enemies": enemies, "errors": []}

func _build_enemy(enemy_id: String, creature_model: Dictionary, variant: Dictionary, variant_id: String, entry_level: int, wave_index: int) -> Dictionary:
	var creature_id := String(creature_model.get("id", "")).strip_edges()
	var base_level := maxi(1, int(creature_model.get("level", 1)))
	var variant_level := base_level
	if not variant.is_empty():
		variant_level = maxi(1, int(variant.get("level", base_level)))
	var level := entry_level if entry_level > 0 else variant_level
	var mult := 1.0
	if not variant.is_empty():
		mult = float(variant.get("stat_multiplier", 1.0))
		if not is_finite(mult) or mult < 0.1:
			mult = 0.1
	var delta := maxi(0, level - base_level)
	var stats: Dictionary = {}
	if typeof(creature_model.get("stats", null)) == TYPE_DICTIONARY:
		stats = creature_model.get("stats", {})
	var hp := maxi(1, int(round(float(stats.get("hp", 1)) * mult)) + delta * LEVEL_HP_BONUS)
	var attack := maxi(1, int(round(float(stats.get("attack", 1)) * mult)) + delta * LEVEL_ATTACK_BONUS)
	var defense := maxi(0, int(round(float(stats.get("defense", 0)) * mult)) + delta * LEVEL_DEFENSE_BONUS)
	var speed := maxi(0, int(round(float(stats.get("speed", 0)) * mult)))
	var enemy_name := String(creature_model.get("name", creature_id))
	if not variant.is_empty():
		var variant_name := String(variant.get("name", "")).strip_edges()
		if not variant_name.is_empty():
			enemy_name = variant_name
	var visuals: Dictionary = {}
	if typeof(creature_model.get("visuals", null)) == TYPE_DICTIONARY:
		visuals = creature_model.get("visuals", {})
	var abilities: Array = []
	if typeof(creature_model.get("abilities", null)) == TYPE_ARRAY:
		for ability in (creature_model.get("abilities", []) as Array):
			if typeof(ability) == TYPE_DICTIONARY:
				abilities.append((ability as Dictionary).duplicate(true))
	var flags: Array = []
	if not variant.is_empty() and typeof(variant.get("flags", null)) == TYPE_ARRAY:
		for flag in (variant.get("flags", []) as Array):
			var text := String(flag).strip_edges()
			if not text.is_empty() and not flags.has(text):
				flags.append(text)
	return {
		"id": enemy_id,
		"enemy_id": enemy_id,
		"creature_id": creature_id,
		"creature_ref": String(creature_model.get("ref", "creatures/%s" % creature_id)),
		"creature_name": String(creature_model.get("name", creature_id)),
		"variant": variant_id,
		"name": enemy_name,
		"level": level,
		"hp": hp,
		"max_hp": hp,
		"attack": attack,
		"defense": defense,
		"speed": speed,
		"is_elite": bool(variant.get("is_elite", false)) if not variant.is_empty() else false,
		"is_boss": bool(variant.get("is_boss", false)) if not variant.is_empty() else false,
		"flags": flags,
		"type": String(creature_model.get("type", "")),
		"abilities": abilities,
		"tactical_preferences": _dict_field(creature_model, "tactical_preferences"),
		"behavior": _dict_field(creature_model, "behavior"),
		"sprite_path": String(visuals.get("sprite_path", "")),
		"frame_size": _dict_field(visuals, "frame_size"),
		"anchor": _dict_field(visuals, "anchor"),
		"wave_index": wave_index,
	}

func _find_variant(creature_model: Dictionary, variant_id: String) -> Dictionary:
	if variant_id.is_empty():
		return {}
	var variants: Variant = creature_model.get("variants", [])
	if typeof(variants) != TYPE_ARRAY:
		return {}
	for raw_variant in (variants as Array):
		if typeof(raw_variant) == TYPE_DICTIONARY and String((raw_variant as Dictionary).get("id", "")).strip_edges() == variant_id:
			return raw_variant
	return {}

func _dict_field(source: Dictionary, key: String) -> Dictionary:
	var value: Variant = source.get(key, null)
	if typeof(value) != TYPE_DICTIONARY:
		return {}
	return (value as Dictionary).duplicate(true)

static func _domain_seed(world_seed_value: int, encounter_ref: String, seed_salt: String, attempt: int) -> int:
	var normalized_world := world_seed_value & 0x7fffffff
	if normalized_world == 0:
		normalized_world = 1
	var normalized_ref := encounter_ref.strip_edges()
	var normalized_salt := seed_salt.strip_edges()
	if normalized_salt.is_empty():
		normalized_salt = normalized_ref.get_file()
	var key := "encounter|%s|%s" % [normalized_ref, normalized_salt]
	var text := "%d|%s|%d" % [normalized_world, key, maxi(1, attempt)]
	var hash := 2166136261
	for byte in text.to_utf8_buffer():
		hash = hash ^ int(byte)
		hash = (hash * 16777619) & 0xffffffff
	var result := hash & 0x7fffffff
	return result if result != 0 else 1

func _floor_id_from_ref(ref: String) -> String:
	var trimmed := ref.strip_edges()
	var parts := trimmed.split("/", true)
	if parts.size() >= 2 and String(parts[0]) == "floors":
		return String(parts[1])
	return ""

func _fail(code: String, message: String) -> Dictionary:
	return {"ok": false, "request": {}, "errors": [{"code": code, "message": message}]}
