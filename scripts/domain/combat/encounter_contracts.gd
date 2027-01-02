extends RefCounted
## Контракты встречи «Исследование → Бой → Application» (этап 4 директивы V2;
## docs/ARCHITECTURE.md §3.1–3.2; docs/ENCOUNTER_COMBAT_LINK.md).
##
## Слой Domain (чистые данные, без Node/UI/файлов/времени/RNG): только словари и
## детерминированные функции сборки/нормализации. Имена полей — как в §3.1–3.2
## плюс идентичность существ контента (`creature_id`/`variant`/`enemy_id`).
## Контракты обратно-совместимы: старые поля сохранены, новые добавляются
## аддитивно (потребители читают через get с fallback).

const OUTCOME_VICTORY := "victory"
const OUTCOME_DEFEAT := "defeat"
const OUTCOME_RETREAT := "retreat"
const OUTCOME_ABORTED := "aborted"
const OUTCOMES := [OUTCOME_VICTORY, OUTCOME_DEFEAT, OUTCOME_RETREAT, OUTCOME_ABORTED]

## EncounterRequest (Exploration → Combat), ARCHITECTURE.md §3.1 + roster врагов.
## `enemies` — массив записей EncounterBuilder: id/enemy_id, creature_id, variant,
## name, level, hp/max_hp, attack, defense, abilities, tactical_preferences...
static func make_request(fields: Dictionary) -> Dictionary:
	var enemies: Array = []
	var raw_enemies: Variant = fields.get("enemies", [])
	if typeof(raw_enemies) == TYPE_ARRAY:
		for entry in (raw_enemies as Array):
			if typeof(entry) == TYPE_DICTIONARY:
				enemies.append((entry as Dictionary).duplicate(true))
	var party: Array = []
	var raw_party: Variant = fields.get("party", [])
	if typeof(raw_party) == TYPE_ARRAY:
		for hero_id in (raw_party as Array):
			var text := String(hero_id).strip_edges()
			if not text.is_empty():
				party.append(text)
	var request := {
		"request_id": String(fields.get("request_id", "")).strip_edges(),
		"encounter_ref": String(fields.get("encounter_ref", "")).strip_edges(),
		"encounter_id": String(fields.get("encounter_id", "")).strip_edges(),
		"floor_id": String(fields.get("floor_id", "")).strip_edges(),
		"title": String(fields.get("title", "")),
		"level": maxi(1, int(fields.get("level", 1))),
		"location_ref": String(fields.get("location_ref", "")).strip_edges(),
		"room_ref": String(fields.get("room_ref", "")).strip_edges(),
		"trigger_id": String(fields.get("trigger_id", "")).strip_edges(),
		"source": String(fields.get("source", "trigger")).strip_edges(),
		"party": party,
		"leader_id": String(fields.get("leader_id", "")).strip_edges(),
		"seed": int(fields.get("seed", 0)),
		"world_seed": int(fields.get("world_seed", 0)),
		"seed_salt": String(fields.get("seed_salt", "")).strip_edges(),
		"attempt": maxi(1, int(fields.get("attempt", 1))),
		"flags": _dict_copy(fields.get("flags", {})),
		"modifiers": _dict_copy(fields.get("modifiers", {})),
		"context": _dict_copy(fields.get("context", {})),
		"enemies": enemies,
	}
	return request

## EncounterResult (Combat → Application), ARCHITECTURE.md §3.2 + идентичность
## существ. `outcome`: victory|defeat|retreat|aborted; `victory` — bool для удобства.
## `enemies[]`: {enemy_id, id, creature_id, variant, name, level, hp_after, max_hp,
## defeated, is_elite, is_boss}; `party[]`: {hero_id, name, hp_after, max_hp, alive}.
## `survivors` — id выживших героев; `enemy_survivors` — id выживших врагов.
static func make_result(fields: Dictionary) -> Dictionary:
	var outcome := String(fields.get("outcome", "")).strip_edges()
	if not OUTCOMES.has(outcome):
		outcome = OUTCOME_VICTORY if bool(fields.get("victory", false)) else OUTCOME_DEFEAT
	var victory := outcome == OUTCOME_VICTORY
	var request: Dictionary = {}
	if typeof(fields.get("request", null)) == TYPE_DICTIONARY:
		request = fields.get("request") as Dictionary
	var party: Array = []
	for raw_entry in _array_of(fields.get("party", [])):
		if typeof(raw_entry) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw_entry
		var hero_id := String(entry.get("hero_id", entry.get("id", ""))).strip_edges()
		var hp_after := maxi(0, int(entry.get("hp_after", entry.get("hp", 0))))
		party.append({
			"hero_id": hero_id,
			"name": String(entry.get("name", "")),
			"hp_after": hp_after,
			"max_hp": maxi(1, int(entry.get("max_hp", maxi(1, hp_after)))),
			"alive": bool(entry.get("alive", hp_after > 0)) and hp_after > 0,
		})
	var enemies: Array = []
	var enemies_defeated := 0
	var enemy_survivors: Array = []
	for raw_enemy in _array_of(fields.get("enemies", [])):
		if typeof(raw_enemy) != TYPE_DICTIONARY:
			continue
		var enemy: Dictionary = raw_enemy
		var enemy_id := String(enemy.get("enemy_id", enemy.get("id", ""))).strip_edges()
		var hp_after := maxi(0, int(enemy.get("hp_after", enemy.get("hp", 0))))
		var defeated := bool(enemy.get("defeated", hp_after <= 0))
		if defeated:
			enemies_defeated += 1
		elif not enemy_id.is_empty():
			enemy_survivors.append(enemy_id)
		enemies.append({
			"enemy_id": enemy_id,
			"id": enemy_id,
			"creature_id": String(enemy.get("creature_id", "")).strip_edges(),
			"variant": String(enemy.get("variant", "")).strip_edges(),
			"name": String(enemy.get("name", "")),
			"level": maxi(1, int(enemy.get("level", 1))),
			"hp_after": hp_after,
			"max_hp": maxi(1, int(enemy.get("max_hp", maxi(1, hp_after)))),
			"defeated": defeated,
			"is_elite": bool(enemy.get("is_elite", false)),
			"is_boss": bool(enemy.get("is_boss", false)),
		})
	var survivors: Array = []
	for hero_entry in party:
		if bool((hero_entry as Dictionary).get("alive", false)):
			var hero_id := String((hero_entry as Dictionary).get("hero_id", "")).strip_edges()
			if not hero_id.is_empty():
				survivors.append(hero_id)
	var events: Array = []
	for raw_event in _array_of(fields.get("events", [])):
		if typeof(raw_event) == TYPE_DICTIONARY:
			events.append((raw_event as Dictionary).duplicate(true))
	# consumables_used: BattleManager.get_rpg_consumable_usage() возвращает
	# вложенную карту `{hero_id: {item_id: count}}`; она сохраняется как есть.
	# Плоская форма `{item_id: count}` (старые фикстуры контракта) также
	# нормализуется без падения, но списание инвентаря работает по вложенной
	# форме (см. GameSession._apply_rpg_consumable_usage).
	var consumables_used := {}
	var raw_consumables: Variant = fields.get("consumables_used", {})
	if typeof(raw_consumables) == TYPE_DICTIONARY:
		for key in (raw_consumables as Dictionary).keys():
			var raw_value: Variant = (raw_consumables as Dictionary)[key]
			var key_text := String(key).strip_edges()
			if key_text.is_empty():
				continue
			if typeof(raw_value) == TYPE_DICTIONARY:
				var nested := {}
				for item_key in (raw_value as Dictionary).keys():
					var item_id := String(item_key).strip_edges()
					if item_id.is_empty():
						continue
					var raw_count: Variant = (raw_value as Dictionary)[item_key]
					var count := 0
					if typeof(raw_count) == TYPE_INT:
						count = int(raw_count)
					elif typeof(raw_count) == TYPE_FLOAT and is_finite(float(raw_count)):
						count = int(raw_count)
					if count > 0:
						nested[item_id] = count
				if not nested.is_empty():
					consumables_used[key_text] = nested
			elif typeof(raw_value) == TYPE_INT or (typeof(raw_value) == TYPE_FLOAT and is_finite(float(raw_value))):
				var flat_count := maxi(0, int(raw_value))
				if flat_count > 0:
					consumables_used[key_text] = flat_count
	return {
		"request_id": String(fields.get("request_id", request.get("request_id", ""))).strip_edges(),
		"encounter_ref": String(fields.get("encounter_ref", request.get("encounter_ref", ""))).strip_edges(),
		"encounter_id": String(fields.get("encounter_id", request.get("encounter_id", ""))).strip_edges(),
		"floor_id": String(fields.get("floor_id", request.get("floor_id", ""))).strip_edges(),
		"title": String(fields.get("title", request.get("title", ""))),
		"outcome": outcome,
		"victory": victory,
		"rounds": maxi(0, int(fields.get("rounds", 0))),
		"elapsed_seconds": maxf(0.0, float(fields.get("elapsed_seconds", 0.0))),
		"seed": int(fields.get("seed", request.get("seed", 0))),
		"attempt": maxi(1, int(fields.get("attempt", request.get("attempt", 1)))),
		"party": party,
		"enemies": enemies,
		"enemies_defeated": enemies_defeated,
		"survivors": survivors,
		"enemy_survivors": enemy_survivors,
		"events": events,
		"consumables_used": consumables_used,
		"orders": _array_dup(fields.get("orders", [])),
		# Этап N4a: сводка боевых приказов/отказов (аддитивное поле; пустой
		# словарь, если приказы не выдавались/старые клиенты).
		"order_summary": _dict_copy(fields.get("order_summary", {})),
		"level": maxi(1, int(fields.get("level", request.get("level", 1)))),
	}

static func validate_result(result: Variant) -> Dictionary:
	if typeof(result) != TYPE_DICTIONARY:
		return {"ok": false, "error": "result_not_dictionary"}
	var data: Dictionary = result
	var outcome := String(data.get("outcome", "")).strip_edges()
	if not OUTCOMES.has(outcome):
		return {"ok": false, "error": "invalid_outcome"}
	var encounter_ref := String(data.get("encounter_ref", "")).strip_edges()
	if encounter_ref.is_empty():
		return {"ok": false, "error": "missing_encounter_ref"}
	return {"ok": true, "error": ""}

static func validate_request(request: Variant) -> Dictionary:
	if typeof(request) != TYPE_DICTIONARY:
		return {"ok": false, "error": "request_not_dictionary"}
	var data: Dictionary = request
	if String(data.get("encounter_ref", "")).strip_edges().is_empty():
		return {"ok": false, "error": "missing_encounter_ref"}
	if String(data.get("request_id", "")).strip_edges().is_empty():
		return {"ok": false, "error": "missing_request_id"}
	if int(data.get("seed", 0)) <= 0:
		return {"ok": false, "error": "invalid_seed"}
	var enemies: Variant = data.get("enemies", [])
	if typeof(enemies) != TYPE_ARRAY or (enemies as Array).is_empty():
		return {"ok": false, "error": "empty_enemy_roster"}
	return {"ok": true, "error": ""}

static func _dict_copy(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {}
	return (raw as Dictionary).duplicate(true)

static func _array_of(raw: Variant) -> Array:
	if typeof(raw) != TYPE_ARRAY:
		return []
	return raw as Array

static func _array_dup(raw: Variant) -> Array:
	if typeof(raw) != TYPE_ARRAY:
		return []
	var copy: Array = []
	for entry in (raw as Array):
		if typeof(entry) == TYPE_DICTIONARY:
			copy.append((entry as Dictionary).duplicate(true))
	return copy
