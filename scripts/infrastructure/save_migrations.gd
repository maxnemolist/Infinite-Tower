extends RefCounted

const SeedPolicy = preload("res://scripts/infrastructure/seed_policy.gd")

const LATEST_SCHEMA_VERSION := 3
const DEFAULT_CONTENT_VERSION := "0.0.0"
const DEFAULT_LOCATION_REF := "floors/camp_foothold"

# Shared numeric guard: integral values in int32 range (JSON numbers arrive as float or int).
static func is_integral_int32(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		var int_value := int(value)
		return int_value >= -2147483648 and int_value <= 2147483647
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0
	return false

## Дефолтные секции схемы v3 (этап 3; docs/SAVE_SYSTEM_V3.md).
## Возвращают новые словари без разделяемых ссылок.
static func default_exploration_state() -> Dictionary:
	return {
		"location_ref": DEFAULT_LOCATION_REF,
		"room_ref": "",
		"position": {"x": 0.0, "y": 0.0},
		"facing": "down",
		"leader_hero_id": "",
		"visited_locations": [],
		"rooms": {},
		"objects": {},
		"encounters_done": [],
		"flags": {},
		"discovered": {},
		"triggers": {},
		"encounters": {},
		"reward_claims": {},
		"world_items": {},
		# Этап N3b: маркер активного забега этажа (аддитивные поля v3).
		# run_floor_id == "" — активного забега нет; run_id — номер забега из
		# floor_progress.run_counter.
		"run_floor_id": "",
		"run_id": 0,
		"run_baseline": {}
	}

## Этап N3b: аддитивная v3-секция `floor_progress` — постоянный мета-прогресс
## забегов по этажам (first_clear/clears/best_stars/runs/уникальные предметы),
## счётчик забегов и последний отчёт (сводка). Старые сейвы без неё получают
## дефолт; миграция продвинутого прогресса из флагов — в GameSession.
static func default_floor_progress_state() -> Dictionary:
	return {
		"run_counter": 0,
		"floors": {},
		"last_report": {}
	}

static func default_narrative_state() -> Dictionary:
	return {"flags": {}, "seen": [], "codex": [], "arc": "", "hero_beats": {}}

static func default_presentation_state() -> Dictionary:
	return {"visual_costumes": {}, "locale": "ru", "settings": {}}

## Этап N3a: аддитивная v3-секция `zov` (Печати Зова, искры персонажей, состояние
## единого призыва). Старые v2/v3-сохранения без неё получают дефолты.
static func default_zov_state() -> Dictionary:
	return {
		"seals": 0,
		"sparks": {},
		"summon": {"total_pulls": 0, "pulls_since_sr_plus": 0, "pulls_since_ssr": 0}
	}

## world_seed для миграции 2→3: детерминированно выводится из starter_seed
## (в v2 world_seed хранился неявно через SeedPolicy.world_seed_from_starter).
static func default_world_seed_for(starter_seed: Variant) -> int:
	var seed_value := 0
	if is_integral_int32(starter_seed) and int(starter_seed) > 0:
		seed_value = int(starter_seed)
	return SeedPolicy.world_seed_from_starter(seed_value)

# Migrates a raw save root to the latest schema version on a deep copy (input is not mutated).
# A missing schema_version is treated as legacy version 0. Future/unknown versions are rejected
# with error_code "unsupported_schema_version". Returns:
# {ok, error, error_code, schema_version, found_schema_version, migrated_from, steps[], root}.
func migrate(raw_root: Variant) -> Dictionary:
	if typeof(raw_root) != TYPE_DICTIONARY:
		return {"ok": false, "error": "корень сохранения не является объектом", "error_code": "invalid_root", "schema_version": 0, "found_schema_version": -1, "migrated_from": 0, "steps": [], "root": {}}
	var source: Dictionary = raw_root
	var detected_or_null: Variant = _detect_schema_version(source)
	if detected_or_null == null:
		return {"ok": false, "error": "поле schema_version должно быть целым числом", "error_code": "invalid_schema_version", "schema_version": 0, "found_schema_version": -1, "migrated_from": 0, "steps": [], "root": {}}
	var detected := int(detected_or_null)
	if detected < 0 or detected > LATEST_SCHEMA_VERSION:
		return {"ok": false, "error": "неподдерживаемая schema_version: %d" % detected, "error_code": "unsupported_schema_version", "schema_version": detected, "found_schema_version": detected, "migrated_from": detected, "steps": [], "root": {}}
	var root: Dictionary = source.duplicate(true)
	var steps: Array[String] = []
	var version := detected
	while version < LATEST_SCHEMA_VERSION:
		var step_result := _apply_step(version, root)
		if not bool(step_result["ok"]):
			return {"ok": false, "error": String(step_result["error"]), "error_code": "missing_migration", "schema_version": version, "found_schema_version": detected, "migrated_from": detected, "steps": steps, "root": {}}
		steps.append(String(step_result["step"]))
		version += 1
	root["schema_version"] = version
	return {"ok": true, "error": "", "error_code": "", "schema_version": version, "found_schema_version": detected, "migrated_from": detected, "steps": steps, "root": root}

func _detect_schema_version(root: Dictionary) -> Variant:
	if not root.has("schema_version"):
		return 0
	var value: Variant = root["schema_version"]
	if not is_integral_int32(value):
		return null
	return int(value)

func _apply_step(from_version: int, root: Dictionary) -> Dictionary:
	match from_version:
		0:
			# Legacy saves without schema_version are normalized to v1 defaults by SaveManager.
			return {"ok": true, "error": "", "step": "0->1"}
		1:
			# Schema v2 adds an optional hero.rpg block (RPG Identity); later stages added
			# optional root fields (gacha/missions/hub/guild_time, and solo-start starter_seed/solo_start)
			# and optional hero fields (generation_seed/appearance). Legacy v1 saves without them
			# stay valid (defaults); SaveManager validates each field only when present.
			return {"ok": true, "error": "", "step": "1->2"}
		2:
			# Schema v3 (этап 3): аддитивные секции content_version/world_seed/exploration/
			# narrative/npcs/presentation. Существующие поля не изменяются; добавляются
			# только дефолты отсутствующих секций (world_seed выводится из starter_seed).
			_migrate_2_to_3(root)
			return {"ok": true, "error": "", "step": "2->3"}
	return {"ok": false, "error": "нет миграции для schema_version: %d" % from_version, "step": ""}

func _migrate_2_to_3(root: Dictionary) -> void:
	if not root.has("content_version"):
		root["content_version"] = DEFAULT_CONTENT_VERSION
	if not root.has("world_seed"):
		root["world_seed"] = default_world_seed_for(root.get("starter_seed", 0))
	if not root.has("exploration"):
		root["exploration"] = default_exploration_state()
	if not root.has("narrative"):
		root["narrative"] = default_narrative_state()
	if not root.has("npcs"):
		root["npcs"] = {}
	if not root.has("presentation"):
		root["presentation"] = default_presentation_state()
	# Этап N3a (схема остаётся v3): Печати Зова/искры/единый призыв и флаг
	# туториала. Старые сохранения с прогрессом считаются прошедшими обучение.
	if not root.has("zov"):
		root["zov"] = default_zov_state()
	if not root.has("tutorial_done"):
		root["tutorial_done"] = true
	# Этап N3b (схема остаётся v3): аддитивная секция меты забегов этажей.
	# Существующая exploration не изменяется миграцией: дефолты полей забега
	# (run_floor_id/run_id/run_baseline) применяет валидация SaveManager.
	if not root.has("floor_progress"):
		root["floor_progress"] = default_floor_progress_state()
