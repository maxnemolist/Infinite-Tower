extends SceneTree

const GuildActivitiesLoader = preload("res://scripts/infrastructure/guild_activities_loader.gd")

const TEST_DIR := "user://content_tests"
const TEST_PATH := "user://content_tests/guild_activities_case.json"

var _passed := 0
var _failed := 0

func _init() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	if dir_error != OK and DirAccess.open(TEST_DIR) == null:
		printerr("FAIL: unable to create test directory %s (error %d)" % [TEST_DIR, dir_error])
		quit(1)
		return
	_run_tests()
	_cleanup()
	print("\nGuildActivitiesLoader tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_real_file()
	_test_missing_file()
	_test_invalid_cases()
	_test_custom_valid_file()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _cleanup() -> void:
	var dir := DirAccess.open(TEST_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		if file_name.begins_with("guild_activities_case.json"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + file_name))

func _write_raw(text: String) -> bool:
	_cleanup()
	var file := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	if file == null:
		_failed += 1
		printerr("FAIL: unable to write guild activities test file")
		return false
	file.store_string(text)
	file.close()
	return true

func _valid_payload() -> Dictionary:
	return {
		"schema_version": 1,
		"activities": [
			{"id": "a_rest", "type": "rest", "label": "Отдых", "description": "Восстановить силы."},
			{"id": "a_study", "type": "study", "label": "Учёба", "description": "Читать записи."}
		]
	}

func _test_real_file() -> void:
	var loader = GuildActivitiesLoader.new()
	var activities: Array[Dictionary] = loader.load_activities()
	_check(activities.size() == 5, "real file: five activities")
	_check(loader.last_error.is_empty(), "real file: no error")
	var types := []
	for activity in activities:
		types.append(String(activity.get("type", "")))
		_check(not String(activity.get("id", "")).is_empty(), "real file: id present")
		_check(not String(activity.get("label", "")).is_empty(), "real file: label present")
		_check(not String(activity.get("description", "")).is_empty(), "real file: description present")
	for required in ["rest", "training", "study", "social", "explore"]:
		_check(types.has(required), "real file: type %s present" % required)

func _test_missing_file() -> void:
	var loader = GuildActivitiesLoader.new()
	var activities: Array[Dictionary] = loader.load_activities("res://data/missing_guild_activities.json")
	_check(activities.is_empty(), "missing: empty result")
	_check(not loader.last_error.is_empty(), "missing: error reported")

func _test_invalid_cases() -> void:
	var cases := []
	cases.append({"name": "bad json", "raw": "{not json"})
	cases.append({"name": "root not object", "raw": "[]"})
	cases.append({"name": "schema missing", "payload": {"activities": [{"id": "a", "type": "rest", "label": "L", "description": "D"}]}})
	cases.append({"name": "schema wrong", "payload": {"schema_version": 2, "activities": [{"id": "a", "type": "rest", "label": "L", "description": "D"}]}})
	cases.append({"name": "activities missing", "payload": {"schema_version": 1}})
	cases.append({"name": "activities empty", "payload": {"schema_version": 1, "activities": []}})
	var too_many := []
	for i in range(9):
		too_many.append({"id": "a%d" % i, "type": "rest", "label": "L", "description": "D"})
	cases.append({"name": "too many activities", "payload": {"schema_version": 1, "activities": too_many}})
	cases.append({"name": "entry not object", "payload": {"schema_version": 1, "activities": ["bad"]}})
	cases.append({"name": "unknown field", "payload": {"schema_version": 1, "activities": [{"id": "a", "type": "rest", "label": "L", "description": "D", "extra": 1}]}})
	cases.append({"name": "empty id", "payload": {"schema_version": 1, "activities": [{"id": " ", "type": "rest", "label": "L", "description": "D"}]}})
	cases.append({"name": "non-string label", "payload": {"schema_version": 1, "activities": [{"id": "a", "type": "rest", "label": 5, "description": "D"}]}})
	cases.append({"name": "empty description", "payload": {"schema_version": 1, "activities": [{"id": "a", "type": "rest", "label": "L", "description": ""}]}})
	cases.append({"name": "invalid type", "payload": {"schema_version": 1, "activities": [{"id": "a", "type": "battle_victory", "label": "L", "description": "D"}]}})
	cases.append({"name": "duplicate id", "payload": {"schema_version": 1, "activities": [
		{"id": "a", "type": "rest", "label": "L", "description": "D"},
		{"id": "a", "type": "study", "label": "L", "description": "D"}
	]}})
	for test_case in cases:
		var raw: String = String(test_case.get("raw", JSON.stringify(test_case.get("payload", {}))))
		if not _write_raw(raw):
			continue
		var loader = GuildActivitiesLoader.new()
		var result: Array[Dictionary] = loader.load_activities(TEST_PATH)
		_check(result.is_empty(), "invalid (%s): rejected" % String(test_case["name"]))
		_check(not loader.last_error.is_empty(), "invalid (%s): error reported" % String(test_case["name"]))

func _test_custom_valid_file() -> void:
	if not _write_raw(JSON.stringify(_valid_payload())):
		return
	var loader = GuildActivitiesLoader.new()
	var result: Array[Dictionary] = loader.load_activities(TEST_PATH)
	_check(result.size() == 2, "custom: two activities loaded")
	_check(loader.last_error.is_empty(), "custom: no error")
	if result.size() == 2:
		_check(String(result[0]["id"]) == "a_rest" and String(result[0]["type"]) == "rest", "custom: first activity normalized")
		_check(String(result[1]["label"]) == "Учёба", "custom: second label preserved")
