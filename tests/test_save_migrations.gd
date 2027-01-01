extends SceneTree

const SaveMigrations = preload("res://scripts/infrastructure/save_migrations.gd")

var _passed := 0
var _failed := 0
var _migrations = SaveMigrations.new()

func _init() -> void:
	_run_tests()
	print("\nSaveMigrations tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_legacy_missing_schema_version()
	_test_explicit_schema_zero()
	_test_current_schema_identity()
	_test_schema_two_migrates_to_latest()
	_test_schema_one_migrates_to_latest()
	_test_future_and_invalid_versions()
	_test_integral_helper()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _test_legacy_missing_schema_version() -> void:
	var raw := {"version": 1, "floor": 2, "gold": 120, "heroes": [{"id": "h001"}]}
	var result: Dictionary = _migrations.migrate(raw)
	_check(bool(result["ok"]) and String(result["error_code"]) == "", "legacy: migrate ok without error code")
	_check(int(result["migrated_from"]) == 0 and int(result["schema_version"]) == SaveMigrations.LATEST_SCHEMA_VERSION, "legacy: migrated from 0 to latest")
	_check((result["steps"] as Array) == ["0->1", "1->2", "2->3"], "legacy: one migration step per schema version")
	_check(SaveMigrations.LATEST_SCHEMA_VERSION == 3, "legacy: latest schema version is 3")
	var root: Dictionary = result["root"]
	_check(int(root.get("schema_version", -1)) == SaveMigrations.LATEST_SCHEMA_VERSION, "legacy: schema_version set")
	_check(int(root.get("floor", 0)) == 2 and int(root.get("gold", 0)) == 120, "legacy: other fields preserved")
	_check(not raw.has("schema_version"), "legacy: input not mutated")
	(root["heroes"][0] as Dictionary)["id"] = "changed"
	_check(String((raw["heroes"][0] as Dictionary).get("id", "")) == "h001", "legacy: nested heroes are deep copied")
	_check(not (root["heroes"][0] as Dictionary).has("rpg"), "legacy: migration does not invent hero rpg")
	_check(root.has("exploration") and root.has("narrative") and root.has("npcs") and root.has("presentation"), "legacy: v3 sections added")

func _test_explicit_schema_zero() -> void:
	var raw := {"version": 1, "schema_version": 0, "floor": 1, "gold": 100}
	var result: Dictionary = _migrations.migrate(raw)
	_check(bool(result["ok"]), "schema 0: migrate ok")
	_check(int(result["migrated_from"]) == 0 and int(result["found_schema_version"]) == 0 and int(result["schema_version"]) == 3, "schema 0: migrated to v3")
	_check((result["steps"] as Array) == ["0->1", "1->2", "2->3"], "schema 0: steps recorded")
	_check(int(raw["schema_version"]) == 0, "schema 0: input not mutated")

func _test_current_schema_identity() -> void:
	var raw := {"version": 1, "schema_version": 3, "floor": 3, "gold": 150, "heroes": [{"id": "h001"}]}
	var result: Dictionary = _migrations.migrate(raw)
	_check(bool(result["ok"]), "identity: ok")
	_check(int(result["migrated_from"]) == 3 and int(result["schema_version"]) == 3, "identity: version unchanged")
	_check((result["steps"] as Array).is_empty(), "identity: no steps")
	var root: Dictionary = result["root"]
	_check(JSON.stringify(root) == JSON.stringify(raw), "identity: content preserved")
	root["floor"] = 99
	(root["heroes"][0] as Dictionary)["id"] = "changed"
	_check(int(raw["floor"]) == 3 and String((raw["heroes"][0] as Dictionary).get("id", "")) == "h001", "identity: result is a deep copy")
	var float_version := {"version": 1, "schema_version": 3.0, "floor": 1, "gold": 100}
	var normalized: Dictionary = _migrations.migrate(float_version)
	_check(bool(normalized["ok"]) and typeof((normalized["root"] as Dictionary)["schema_version"]) == TYPE_INT, "identity: float schema_version normalized to int")

func _test_schema_two_migrates_to_latest() -> void:
	var raw := {
		"version": 1, "schema_version": 2, "floor": 4, "gold": 222,
		"starter_seed": 424242, "solo_start": true,
		"heroes": [{"id": "h001", "name": "Рейн", "class": "Воин", "level": 2, "hp": 10, "max_hp": 10, "attack": 3, "defense": 1, "alive": true, "xp": 5}]
	}
	var result: Dictionary = _migrations.migrate(raw)
	_check(bool(result["ok"]), "schema 2: migrate ok")
	_check(int(result["migrated_from"]) == 2 and int(result["schema_version"]) == 3, "schema 2: migrated to v3")
	_check((result["steps"] as Array) == ["2->3"], "schema 2: 2->3 step recorded")
	var root: Dictionary = result["root"]
	_check(int(root.get("schema_version", -1)) == 3, "schema 2: schema_version updated")
	_check(int(root.get("floor", 0)) == 4 and int(root.get("gold", 0)) == 222, "schema 2: old fields preserved")
	_check(int(root.get("starter_seed", 0)) == 424242 and bool(root.get("solo_start", false)), "schema 2: solo fields preserved")
	_check(JSON.stringify(root["heroes"]) == JSON.stringify(raw["heroes"]), "schema 2: heroes preserved verbatim")
	_check(String(root.get("content_version", "")) == SaveMigrations.DEFAULT_CONTENT_VERSION, "schema 2: content_version default")
	_check(int(root.get("world_seed", 0)) > 1, "schema 2: world_seed derived from starter_seed")
	_check(JSON.stringify(root.get("exploration", {})) == JSON.stringify(SaveMigrations.default_exploration_state()), "schema 2: exploration defaults")
	_check(JSON.stringify(root.get("narrative", {})) == JSON.stringify(SaveMigrations.default_narrative_state()), "schema 2: narrative defaults")
	_check((root.get("npcs", null) as Dictionary).is_empty(), "schema 2: npcs empty")
	_check(JSON.stringify(root.get("presentation", {})) == JSON.stringify(SaveMigrations.default_presentation_state()), "schema 2: presentation defaults")
	_check(int(raw["schema_version"]) == 2, "schema 2: input not mutated")

func _test_schema_one_migrates_to_latest() -> void:
	var raw := {"version": 1, "schema_version": 1, "floor": 3, "gold": 150, "heroes": [{"id": "h001"}]}
	var result: Dictionary = _migrations.migrate(raw)
	_check(bool(result["ok"]), "schema 1: migrate ok")
	_check(int(result["migrated_from"]) == 1 and int(result["found_schema_version"]) == 1 and int(result["schema_version"]) == 3, "schema 1: migrated to v3")
	_check((result["steps"] as Array) == ["1->2", "2->3"], "schema 1: 1->2->3 steps recorded")
	var root: Dictionary = result["root"]
	_check(int(root.get("schema_version", -1)) == 3, "schema 1: schema_version updated")
	_check(int(root.get("floor", 0)) == 3 and int(root.get("gold", 0)) == 150, "schema 1: content preserved")
	_check(not (root["heroes"][0] as Dictionary).has("rpg"), "schema 1: hero rpg stays absent")
	_check(int(raw["schema_version"]) == 1, "schema 1: input not mutated")
	(root["heroes"][0] as Dictionary)["id"] = "changed"
	_check(String((raw["heroes"][0] as Dictionary).get("id", "")) == "h001", "schema 1: deep copy")
	var float_version := {"version": 1, "schema_version": 1.0, "floor": 1, "gold": 100}
	var normalized: Dictionary = _migrations.migrate(float_version)
	_check(bool(normalized["ok"]) and int((normalized["root"] as Dictionary)["schema_version"]) == 3 and typeof((normalized["root"] as Dictionary)["schema_version"]) == TYPE_INT, "schema 1: float version normalized and migrated")

func _test_future_and_invalid_versions() -> void:
	var future: Dictionary = _migrations.migrate({"version": 1, "schema_version": 4})
	_check(not bool(future["ok"]) and String(future["error_code"]) == "unsupported_schema_version", "future: unsupported error code")
	_check(int(future.get("found_schema_version", -1)) == 4 and String(future["error"]) == "неподдерживаемая schema_version: 4", "future: found version and message")
	_check((future["root"] as Dictionary).is_empty(), "future: no root on failure")
	var negative: Dictionary = _migrations.migrate({"version": 1, "schema_version": -1})
	_check(not bool(negative["ok"]) and String(negative["error_code"]) == "unsupported_schema_version" and int(negative.get("found_schema_version", 0)) == -1, "negative: unsupported with version")
	var sentinel_like: Dictionary = _migrations.migrate({"version": 1, "schema_version": -999999999})
	_check(not bool(sentinel_like["ok"]) and String(sentinel_like["error_code"]) == "unsupported_schema_version", "negative int: unsupported, not invalid type")
	var invalid_cases := [["string", "1"], ["null", null], ["bool", true], ["fractional", 1.5], ["array", []], ["object", {}], ["overflow", 2147483648]]
	for entry in invalid_cases:
		var result: Dictionary = _migrations.migrate({"version": 1, "schema_version": entry[1]})
		_check(not bool(result["ok"]) and String(result["error_code"]) == "invalid_schema_version", "invalid (%s): invalid_schema_version code" % String(entry[0]))
	var non_dict: Dictionary = _migrations.migrate([])
	_check(not bool(non_dict["ok"]) and String(non_dict["error_code"]) == "invalid_root", "non-dict: invalid_root code")

func _test_integral_helper() -> void:
	_check(SaveMigrations.is_integral_int32(0) and SaveMigrations.is_integral_int32(2147483647), "helper: int bounds accepted")
	_check(not SaveMigrations.is_integral_int32(2147483648) and not SaveMigrations.is_integral_int32(-2147483649), "helper: out of range rejected")
	_check(SaveMigrations.is_integral_int32(1.0) and not SaveMigrations.is_integral_int32(1.5), "helper: float integral check")
	_check(not SaveMigrations.is_integral_int32(true) and not SaveMigrations.is_integral_int32(null) and not SaveMigrations.is_integral_int32("1"), "helper: non-numeric rejected")
	_check(not SaveMigrations.is_integral_int32(INF) and not SaveMigrations.is_integral_int32(NAN), "helper: non-finite rejected")
