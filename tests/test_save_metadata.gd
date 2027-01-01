extends SceneTree

const SaveManagerScript = preload("res://scripts/core/save_manager.gd")
const SaveMigrations = preload("res://scripts/infrastructure/save_migrations.gd")

const TEST_DIR := "user://save_manager_tests"
const TEST_PATH := "user://save_manager_tests/save_metadata.json"

var _passed := 0
var _failed := 0

func _init() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	if dir_error != OK and DirAccess.open(TEST_DIR) == null:
		printerr("FAIL: unable to create test directory %s (error %d)" % [TEST_DIR, dir_error])
		quit(1)
		return
	_cleanup()
	_run_tests()
	_cleanup()
	print("\nSaveMetadata tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_new_save_has_metadata()
	_test_revision_increments_and_backup()
	_test_reload_continues_revision()
	_test_explicit_metadata_from_state()
	_test_legacy_v1_without_metadata_loads_and_migrates()
	_test_schema_zero_is_migrated()
	_test_schema_zero_backup_recovered()
	_test_future_schema_version_is_unsupported()
	_test_schema_version_edge_cases_through_manager()
	_test_invalid_metadata_is_rejected()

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
		if file_name.begins_with("save_metadata.json"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + file_name))

func _write_raw(text: String) -> bool:
	return _write_raw_to(TEST_PATH, text)

func _write_raw_to(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_failed += 1
		printerr("FAIL: unable to write metadata test file")
		return false
	file.store_string(text)
	file.close()
	return true

func _payload_with_schema(schema_value: Variant) -> Dictionary:
	return {
		"version": 1,
		"schema_version": schema_value,
		"heroes": _make_state()["heroes"],
		"floor": 2,
		"gold": 150,
		"content_version": SaveMigrations.DEFAULT_CONTENT_VERSION,
		"world_seed": 20260101,
		"exploration": SaveMigrations.default_exploration_state(),
		"narrative": SaveMigrations.default_narrative_state(),
		"npcs": {},
		"presentation": SaveMigrations.default_presentation_state()
	}

func _make_state() -> Dictionary:
	return {
		"heroes": [
			{
				"id": "h001",
				"name": "Рейн",
				"class": "Воин",
				"level": 1,
				"hp": 145,
				"max_hp": 145,
				"attack": 22,
				"defense": 8,
				"alive": true,
				"xp": 0
			}
		],
		"floor": 2,
		"gold": 150
	}

func _test_new_save_has_metadata() -> void:
	_cleanup()
	var manager = SaveManagerScript.new(TEST_PATH, "client-test")
	_check(manager.save_game(_make_state()), "new save: saved")
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK, "new save: loads OK")
	_check(int(loaded.get("schema_version", 0)) == 3, "new save: schema_version 3")
	_check(String(loaded.get("profile_id", "")) == "local-profile", "new save: default profile_id")
	_check(String(loaded.get("client_id", "")) == "client-test", "new save: client_id from constructor")
	_check(int(loaded.get("revision", 0)) == 1, "new save: revision 1")
	_check(int(loaded.get("base_revision", -1)) == 0, "new save: base_revision 0")
	_check(String(loaded.get("operation_id", "")).begins_with("op-"), "new save: operation_id generated")
	_check(not String(loaded.get("updated_at", "")).is_empty(), "new save: updated_at set")
	_check(manager.revision == 1 and manager.profile_id == "local-profile", "new save: manager tracks metadata")
	_check(manager.client_id == "client-test", "new save: manager tracks client_id")
	_check(String(loaded.get("content_version", "")) == SaveMigrations.DEFAULT_CONTENT_VERSION, "new save: v3 content_version default")
	_check(typeof(loaded.get("world_seed", null)) == TYPE_INT and int(loaded.get("world_seed", 0)) > 0, "new save: v3 world_seed present")
	_check(loaded.has("exploration") and loaded.has("narrative") and loaded.has("npcs") and loaded.has("presentation"), "new save: v3 sections present")

func _test_revision_increments_and_backup() -> void:
	_cleanup()
	var manager = SaveManagerScript.new(TEST_PATH)
	_check(manager.save_game(_make_state()), "revision: first save")
	var first: Dictionary = manager.load_game()
	var first_operation := String(first.get("operation_id", ""))
	_check(manager.save_game(_make_state()), "revision: second save")
	var second: Dictionary = manager.load_game()
	_check(int(second.get("revision", 0)) == 2, "revision: second save revision 2")
	_check(int(second.get("base_revision", -1)) == 1, "revision: second save base_revision 1")
	_check(String(second.get("operation_id", "")) != first_operation, "revision: operation_id unique")
	var backup_manager = SaveManagerScript.new(TEST_PATH + ".bak")
	var backup: Dictionary = backup_manager.load_game()
	_check(backup_manager.last_load_status == SaveManagerScript.LOAD_OK, "revision: backup valid")
	_check(int(backup.get("revision", 0)) == 1, "revision: backup keeps previous revision")
	_check(int(backup.get("base_revision", -1)) == 0, "revision: backup keeps previous base_revision")

func _test_reload_continues_revision() -> void:
	_cleanup()
	var manager = SaveManagerScript.new(TEST_PATH, "client-a")
	manager.save_game(_make_state())
	manager.save_game(_make_state())
	var reloaded_manager = SaveManagerScript.new(TEST_PATH, "client-b")
	var loaded: Dictionary = reloaded_manager.load_game()
	_check(reloaded_manager.last_load_status == SaveManagerScript.LOAD_OK, "reload: loads OK")
	_check(reloaded_manager.revision == 2, "reload: revision restored")
	_check(reloaded_manager.profile_id == "local-profile", "reload: profile restored")
	_check(reloaded_manager.client_id == "client-a", "reload: client restored from save")
	_check(reloaded_manager.save_game(_make_state()), "reload: next save succeeds")
	var after: Dictionary = reloaded_manager.load_game()
	_check(int(after.get("revision", 0)) == 3, "reload: next revision 3")
	_check(int(after.get("base_revision", -1)) == 2, "reload: next base_revision 2")

func _test_explicit_metadata_from_state() -> void:
	_cleanup()
	var manager = SaveManagerScript.new(TEST_PATH)
	var state := _make_state()
	state["profile_id"] = "profile-42"
	state["client_id"] = "device-A"
	state["operation_id"] = "op-fixed"
	state["updated_at"] = "2026-12-31 00:00:00"
	state["base_revision"] = 0
	_check(manager.save_game(state), "explicit: save succeeds")
	var loaded: Dictionary = manager.load_game()
	_check(String(loaded.get("profile_id", "")) == "profile-42", "explicit: profile_id preserved")
	_check(String(loaded.get("client_id", "")) == "device-A", "explicit: client_id preserved")
	_check(String(loaded.get("operation_id", "")) == "op-fixed", "explicit: operation_id preserved")
	_check(String(loaded.get("updated_at", "")) == "2026-12-31 00:00:00", "explicit: updated_at preserved")
	_check(int(loaded.get("revision", 0)) == 1, "explicit: revision still managed by manager")

func _test_legacy_v1_without_metadata_loads_and_migrates() -> void:
	_cleanup()
	var legacy := {
		"version": 1,
		"heroes": _make_state()["heroes"],
		"floor": 2,
		"gold": 150
	}
	if not _write_raw(JSON.stringify(legacy)):
		return
	var manager = SaveManagerScript.new(TEST_PATH)
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK, "legacy: loads OK")
	_check(int(loaded.get("floor", 0)) == 2 and int(loaded.get("gold", 0)) == 150, "legacy: game state preserved")
	_check(int(loaded.get("schema_version", 0)) == 3, "legacy: default schema_version 3")
	_check(int(loaded.get("revision", -1)) == 0, "legacy: default revision 0")
	_check(String(loaded.get("profile_id", "")) == "local-profile", "legacy: default profile_id")
	_check(String(loaded.get("operation_id", "x")).is_empty(), "legacy: empty operation_id")
	_check(typeof(loaded.get("guild_time", null)) == TYPE_INT and int(loaded.get("guild_time", -1)) == 0, "legacy: default guild_time 0")
	_check(manager.save_game({"heroes": loaded["heroes"], "floor": loaded["floor"], "gold": loaded["gold"]}), "legacy: migration save succeeds")
	var saved_text := FileAccess.get_file_as_string(TEST_PATH)
	var parsed: Variant = JSON.parse_string(saved_text)
	_check(typeof(parsed) == TYPE_DICTIONARY, "legacy: saved JSON parses")
	if typeof(parsed) == TYPE_DICTIONARY:
		var saved: Dictionary = parsed
		_check(int(saved.get("revision", 0)) == 1, "legacy: new save has revision 1")
		_check(String(saved.get("operation_id", "")).begins_with("op-"), "legacy: new save has operation_id")

func _test_schema_zero_is_migrated() -> void:
	_cleanup()
	var raw := {
		"version": 1,
		"schema_version": 0,
		"heroes": _make_state()["heroes"],
		"floor": 2,
		"gold": 150
	}
	if not _write_raw(JSON.stringify(raw)):
		return
	var manager = SaveManagerScript.new(TEST_PATH)
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK, "schema 0: loads via migration")
	_check(int(loaded.get("schema_version", 0)) == 3, "schema 0: migrated to schema 3")
	_check(int(loaded.get("floor", 0)) == 2 and int(loaded.get("gold", 0)) == 150, "schema 0: game state preserved")
	_check(manager.save_game({"heroes": loaded["heroes"], "floor": loaded["floor"], "gold": loaded["gold"]}), "schema 0: save after migration succeeds")
	_check(int(manager.load_game().get("schema_version", 0)) == 3, "schema 0: reload keeps schema 3")
	_cleanup()

func _test_schema_zero_backup_recovered() -> void:
	_cleanup()
	if not _write_raw_to(TEST_PATH + ".bak", JSON.stringify(_payload_with_schema(0))):
		return
	if not _write_raw("{ broken"):
		return
	var manager = SaveManagerScript.new(TEST_PATH)
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_RECOVERED_FROM_BACKUP, "schema 0 backup: recovered from backup")
	_check(int(loaded.get("schema_version", 0)) == 3, "schema 0 backup: migrated to schema 3")
	_check(int(loaded.get("floor", 0)) == 2 and int(loaded.get("gold", 0)) == 150, "schema 0 backup: game state preserved")
	_cleanup()

func _test_future_schema_version_is_unsupported() -> void:
	_cleanup()
	var manager = SaveManagerScript.new(TEST_PATH)
	_check(manager.save_game(_make_state()), "future schema: first save succeeds")
	_check(manager.save_game(_make_state()), "future schema: second save creates backup")
	if not _write_raw(JSON.stringify(_payload_with_schema(4))):
		return
	var loaded: Dictionary = manager.load_game()
	_check(loaded.is_empty(), "future schema: load returns empty")
	_check(manager.last_load_status == SaveManagerScript.LOAD_UNSUPPORTED_VERSION, "future schema: UNSUPPORTED_VERSION status")
	_check(manager.last_found_version == 4, "future schema: found version reported")
	_check(not manager.last_archived_path.is_empty() and FileAccess.file_exists(manager.last_archived_path), "future schema: future save archived")
	_check(FileAccess.file_exists(TEST_PATH + ".bak"), "future schema: backup is not auto-loaded or deleted")
	_check(not FileAccess.file_exists(TEST_PATH), "future schema: primary moved to archive")
	_cleanup()

func _test_schema_version_edge_cases_through_manager() -> void:
	var cases := [
		{"name": "negative", "value": -1, "status": SaveManagerScript.LOAD_UNSUPPORTED_VERSION},
		{"name": "string", "value": "1", "status": SaveManagerScript.LOAD_INVALID_STRUCTURE},
		{"name": "bool", "value": true, "status": SaveManagerScript.LOAD_INVALID_STRUCTURE},
		{"name": "fractional", "value": 1.5, "status": SaveManagerScript.LOAD_INVALID_STRUCTURE},
		{"name": "null", "value": null, "status": SaveManagerScript.LOAD_INVALID_STRUCTURE},
		{"name": "float 0.0", "value": 0.0, "status": SaveManagerScript.LOAD_OK},
		{"name": "float 1.0", "value": 1.0, "status": SaveManagerScript.LOAD_OK},
		{"name": "float 2.0", "value": 2.0, "status": SaveManagerScript.LOAD_OK},
		{"name": "float 3.0", "value": 3.0, "status": SaveManagerScript.LOAD_OK}
	]
	for test_case in cases:
		_cleanup()
		if not _write_raw(JSON.stringify(_payload_with_schema(test_case["value"]))):
			continue
		var manager = SaveManagerScript.new(TEST_PATH)
		var loaded: Dictionary = manager.load_game()
		var case_name := String(test_case["name"])
		var expected_status := int(test_case["status"])
		_check(manager.last_load_status == expected_status, "schema edge (%s): expected status" % case_name)
		if expected_status == SaveManagerScript.LOAD_OK:
			_check(int(loaded.get("schema_version", 0)) == 3 and typeof(loaded.get("schema_version")) == TYPE_INT, "schema edge (%s): normalized schema_version 3" % case_name)
			_check(int(loaded.get("floor", 0)) == 2 and int(loaded.get("gold", 0)) == 150, "schema edge (%s): state preserved" % case_name)
		else:
			_check(loaded.is_empty(), "schema edge (%s): empty result" % case_name)
			_check(not manager.last_archived_path.is_empty(), "schema edge (%s): primary archived" % case_name)
	_cleanup()

func _test_invalid_metadata_is_rejected() -> void:
	var base := {
		"version": 1,
		"heroes": _make_state()["heroes"],
		"floor": 1,
		"gold": 100,
		"profile_id": "p1",
		"client_id": "c1",
		"revision": 1,
		"base_revision": 0,
		"operation_id": "op-1",
		"updated_at": "2026-12-31 00:00:00",
		"schema_version": 2
	}
	var cases: Array[Dictionary] = []
	var empty_profile := base.duplicate(true)
	empty_profile["profile_id"] = "  "
	cases.append({"name": "empty profile_id", "payload": empty_profile})
	var numeric_profile := base.duplicate(true)
	numeric_profile["profile_id"] = 123
	cases.append({"name": "numeric profile_id", "payload": numeric_profile})
	var empty_client := base.duplicate(true)
	empty_client["client_id"] = ""
	cases.append({"name": "empty client_id", "payload": empty_client})
	var negative_revision := base.duplicate(true)
	negative_revision["revision"] = -1
	cases.append({"name": "negative revision", "payload": negative_revision})
	var string_revision := base.duplicate(true)
	string_revision["revision"] = "1"
	cases.append({"name": "string revision", "payload": string_revision})
	var negative_base := base.duplicate(true)
	negative_base["base_revision"] = -1
	cases.append({"name": "negative base_revision", "payload": negative_base})
	var empty_operation := base.duplicate(true)
	empty_operation["operation_id"] = ""
	cases.append({"name": "empty operation_id", "payload": empty_operation})
	var numeric_updated := base.duplicate(true)
	numeric_updated["updated_at"] = 5
	cases.append({"name": "numeric updated_at", "payload": numeric_updated})
	var manager = SaveManagerScript.new(TEST_PATH)
	for test_case in cases:
		_cleanup()
		if not _write_raw(JSON.stringify(test_case["payload"])):
			continue
		var loaded: Dictionary = manager.load_game()
		var case_name := String(test_case["name"])
		_check(loaded.is_empty(), "invalid metadata (%s): empty result" % case_name)
		_check(manager.last_load_status == SaveManagerScript.LOAD_INVALID_STRUCTURE, "invalid metadata (%s): INVALID_STRUCTURE" % case_name)
		_check(not manager.last_archived_path.is_empty() and FileAccess.file_exists(manager.last_archived_path), "invalid metadata (%s): archived" % case_name)
