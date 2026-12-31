extends RefCounted

const LATEST_SCHEMA_VERSION := 2

# Shared numeric guard: integral values in int32 range (JSON numbers arrive as float or int).
static func is_integral_int32(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		var int_value := int(value)
		return int_value >= -2147483648 and int_value <= 2147483647
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0
	return false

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

func _apply_step(from_version: int, _root: Dictionary) -> Dictionary:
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
	return {"ok": false, "error": "нет миграции для schema_version: %d" % from_version, "step": ""}
