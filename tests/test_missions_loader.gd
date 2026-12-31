extends SceneTree

const MissionsLoader = preload("res://scripts/infrastructure/missions_loader.gd")

const TEST_DIR := "user://missions_loader_tests"
const TEST_PATH := "user://missions_loader_tests/missions.json"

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
	print("\nMissionsLoader tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _cleanup() -> void:
	var dir := DirAccess.open(TEST_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + file_name))

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _write_text(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.close()
	return true

func _write_json(payload: Variant) -> bool:
	return _write_text(TEST_PATH, JSON.stringify(payload))

func _mission(overrides: Dictionary = {}) -> Dictionary:
	var mission := {
		"id": "mission_test",
		"title": "Тестовое задание",
		"description": "Описание тестового задания.",
		"objective": {"type": "win_battles", "required": 2},
		"rewards": {"gold": 10}
	}
	for key in overrides.keys():
		if overrides[key] == null:
			mission.erase(key)
		else:
			mission[key] = overrides[key]
	return mission

func _load_root(payload: Variant) -> Dictionary:
	if not _write_json(payload):
		return {"write_failed": true, "missions": [], "error": ""}
	var loader = MissionsLoader.new()
	var missions: Array[Dictionary] = loader.load_missions(TEST_PATH)
	return {"missions": missions, "error": loader.last_error}

func _load_mission(mission: Variant) -> Dictionary:
	return _load_root({"schema_version": 1, "missions": [mission]})

func _run_tests() -> void:
	_test_real_content()
	_test_missing_and_invalid_files()
	_test_invalid_root()
	_test_invalid_missions()
	_test_invalid_objective()
	_test_invalid_rewards()
	_test_valid_variants()

func _test_real_content() -> void:
	var loader = MissionsLoader.new()
	var missions: Array[Dictionary] = loader.load_missions()
	_check(loader.last_error.is_empty(), "real: no load error")
	_check(missions.size() == 9, "real: nine missions")
	var expected_ids := [
		"mission_first_victory",
		"mission_floor_3",
		"mission_solo_milestone",
		"mission_first_summon",
		"mission_party_of_three",
		"mission_guild_life",
		"mission_scouts",
		"mission_five_victories",
		"mission_floor_8"
	]
	for index in range(mini(expected_ids.size(), missions.size())):
		_check(String(missions[index].get("id", "")) == expected_ids[index], "real: mission %d id is %s" % [index + 1, expected_ids[index]])
		_check(not String(missions[index].get("title", "")).strip_edges().is_empty(), "real: mission %d has title" % (index + 1))
		_check(not String(missions[index].get("description", "")).strip_edges().is_empty(), "real: mission %d has description" % (index + 1))
	if missions.size() == 9:
		var first: Dictionary = missions[0]
		_check(String(first.get("title", "")) == "Первый шаг к вершине", "real: first mission title")
		var first_objective: Dictionary = first.get("objective", {})
		_check(String(first_objective.get("type", "")) == "win_battles", "real: first mission objective type")
		_check(typeof(first_objective.get("required", null)) == TYPE_INT and int(first_objective.get("required", 0)) == 1, "real: first mission required int 1")
		var first_rewards: Dictionary = first.get("rewards", {})
		_check(typeof(first_rewards.get("gold", null)) == TYPE_INT and int(first_rewards.get("gold", -1)) == 40, "real: first mission reward gold 40")
		var expected_content := {
			"mission_floor_3": {"title": "Третий рубеж", "type": "reach_floor", "required": 3, "gold": 60},
			"mission_solo_milestone": {"title": "Сольный рубеж", "type": "reach_floor", "required": 6, "gold": 80},
			"mission_first_summon": {"title": "Зов Башни", "type": "summon_heroes", "required": 1, "gold": 60},
			"mission_party_of_three": {"title": "Собранный отряд", "type": "party_size", "required": 3, "gold": 80},
			"mission_guild_life": {"title": "Жизнь гильдии", "type": "guild_days", "required": 3, "gold": 45},
			"mission_scouts": {"title": "Глаза гильдии", "type": "explore_successes", "required": 2, "gold": 35},
			"mission_five_victories": {"title": "Проверка отряда", "type": "win_battles", "required": 5, "gold": 120},
			"mission_floor_8": {"title": "Глубина Башни", "type": "reach_floor", "required": 8, "gold": 180}
		}
		for index in range(1, missions.size()):
			var mission: Dictionary = missions[index]
			var mission_id := String(mission.get("id", ""))
			_check(expected_content.has(mission_id), "real: known mission id %s" % mission_id)
			if not expected_content.has(mission_id):
				continue
			var expected: Dictionary = expected_content[mission_id]
			var mission_objective: Dictionary = mission.get("objective", {})
			var mission_rewards: Dictionary = mission.get("rewards", {})
			_check(String(mission.get("title", "")) == String(expected["title"]), "real: %s title" % mission_id)
			_check(String(mission_objective.get("type", "")) == String(expected["type"]), "real: %s objective type %s" % [mission_id, String(expected["type"])])
			_check(int(mission_objective.get("required", 0)) == int(expected["required"]), "real: %s required %d" % [mission_id, int(expected["required"])])
			_check(int(mission_rewards.get("gold", -1)) == int(expected["gold"]), "real: %s reward gold %d" % [mission_id, int(expected["gold"])])
		var types := {}
		var total_reward := 0
		for mission in missions:
			var objective: Dictionary = mission.get("objective", {})
			types[String(objective.get("type", ""))] = true
			_check(typeof(objective.get("required", null)) == TYPE_INT and int(objective.get("required", 0)) >= 1, "real: %s required positive int" % String(mission.get("id", "")))
			var rewards: Dictionary = mission.get("rewards", {})
			_check(typeof(rewards.get("gold", null)) == TYPE_INT and int(rewards.get("gold", -1)) >= 0, "real: %s gold non-negative int" % String(mission.get("id", "")))
			total_reward += int(rewards.get("gold", 0))
		_check(types.has("win_battles") and types.has("reach_floor") and types.has("guild_days") and types.has("explore_successes"), "real: four base objective types are covered")
		_check(types.has("summon_heroes") and types.has("party_size"), "real: summon_heroes and party_size objective types are covered")
		_check(total_reward == 700, "real: total mission reward is 700 gold")

func _test_missing_and_invalid_files() -> void:
	var loader = MissionsLoader.new()
	var missing := loader.load_missions("res://data/__missing_missions__.json")
	_check(missing.is_empty() and not loader.last_error.is_empty(), "files: missing file fails with error")
	if not _write_text(TEST_PATH, "{ broken json"):
		_check(false, "files: unable to write broken JSON")
		return
	loader = MissionsLoader.new()
	_check(loader.load_missions(TEST_PATH).is_empty() and loader.last_error.contains("JSON"), "files: broken JSON fails")
	if not _write_text(TEST_PATH, ""):
		_check(false, "files: unable to write empty file")
		return
	loader = MissionsLoader.new()
	_check(loader.load_missions(TEST_PATH).is_empty() and not loader.last_error.is_empty(), "files: empty file fails")

func _test_invalid_root() -> void:
	var cases: Array = [
		[[], "root array"],
		["text", "root string"],
		[42, "root number"],
		[{"missions": [_mission()]}, "missing schema_version"],
		[{"schema_version": "1", "missions": [_mission()]}, "string schema_version"],
		[{"schema_version": 1.5, "missions": [_mission()]}, "fractional schema_version"],
		[{"schema_version": 2, "missions": [_mission()]}, "unsupported schema_version"],
		[{"schema_version": 0, "missions": [_mission()]}, "schema_version 0"],
		[{"schema_version": 1, "missions": [_mission()], "extra": true}, "unknown root field"],
		[{"schema_version": 1}, "missing missions"],
		[{"schema_version": 1, "missions": {}}, "missions object"],
		[{"schema_version": 1, "missions": []}, "empty missions"],
		[{"schema_version": 1, "missions": ["mission"]}, "mission not object"]
	]
	for case in cases:
		var result := _load_root(case[0])
		_check(not bool(result.get("write_failed", false)), "root: write (%s)" % String(case[1]))
		_check((result["missions"] as Array).is_empty() and not String(result["error"]).is_empty(), "root: rejects %s" % String(case[1]))
	var too_many: Array = []
	for index in range(MissionsLoader.MAX_MISSIONS + 1):
		too_many.append(_mission({"id": "mission_%d" % index}))
	var many_result := _load_root({"schema_version": 1, "missions": too_many})
	_check((many_result["missions"] as Array).is_empty() and String(many_result["error"]).contains("больше"), "root: rejects more than max missions")
	var max_missions: Array = []
	for index in range(MissionsLoader.MAX_MISSIONS):
		max_missions.append(_mission({"id": "mission_%d" % index}))
	var max_result := _load_root({"schema_version": 1, "missions": max_missions})
	_check(not bool(max_result.get("write_failed", false)) and (max_result["missions"] as Array).size() == MissionsLoader.MAX_MISSIONS, "root: accepts max missions")
	# Integral float schema 1.0 (JSON numbers decode as float) is accepted.
	var float_schema_path := TEST_PATH
	_check(_write_text(float_schema_path, '{"schema_version": 1.0, "missions": [{"id":"m","title":"T","description":"D","objective":{"type":"win_battles","required":1},"rewards":{"gold":1}}]}'), "root: write float schema")
	var float_loader = MissionsLoader.new()
	var float_missions: Array[Dictionary] = float_loader.load_missions(float_schema_path)
	_check(float_missions.size() == 1 and float_loader.last_error.is_empty(), "root: integral float schema_version accepted")

func _test_invalid_missions() -> void:
	var cases: Array = [
		[_mission({"id": null}), "missing id"],
		[_mission({"title": null}), "missing title"],
		[_mission({"description": null}), "missing description"],
		[_mission({"objective": null}), "missing objective"],
		[_mission({"rewards": null}), "missing rewards"],
		[_mission({"extra": 1}), "unknown field"],
		[_mission({"id": ""}), "empty id"],
		[_mission({"id": "   "}), "whitespace id"],
		[_mission({"id": 7}), "non-string id"],
		[_mission({"title": ""}), "empty title"],
		[_mission({"title": "  "}), "whitespace title"],
		[_mission({"title": 7}), "non-string title"],
		[_mission({"description": ""}), "empty description"],
		[_mission({"description": 7}), "non-string description"]
	]
	for case in cases:
		var result := _load_mission(case[0])
		_check(not bool(result.get("write_failed", false)), "mission: write (%s)" % String(case[1]))
		_check((result["missions"] as Array).is_empty() and not String(result["error"]).is_empty(), "mission: rejects %s" % String(case[1]))
	var duplicate := _load_root({"schema_version": 1, "missions": [_mission(), _mission()]})
	_check((duplicate["missions"] as Array).is_empty() and String(duplicate["error"]).contains("дублирующийся"), "mission: rejects duplicate id")
	var duplicate_trim := _load_root({"schema_version": 1, "missions": [_mission({"id": "mission_test"}), _mission({"id": " mission_test "})]})
	_check((duplicate_trim["missions"] as Array).is_empty() and String(duplicate_trim["error"]).contains("дублирующийся"), "mission: rejects duplicate id after trim")

func _test_invalid_objective() -> void:
	var cases: Array = [
		[_mission({"objective": "win_battles"}), "objective not object"],
		[_mission({"objective": {"required": 1}}), "missing objective type"],
		[_mission({"objective": {"type": "win_battles"}}), "missing required"],
		[_mission({"objective": {"type": "win_battles", "required": 1, "extra": 1}}), "unknown objective field"],
		[_mission({"objective": {"type": "unknown_type", "required": 1}}), "unknown objective type"],
		[_mission({"objective": {"type": "  ", "required": 1}}), "empty objective type"],
		[_mission({"objective": {"type": 1, "required": 1}}), "non-string objective type"],
		[_mission({"objective": {"type": "win_battles", "required": 0}}), "required zero"],
		[_mission({"objective": {"type": "win_battles", "required": -1}}), "negative required"],
		[_mission({"objective": {"type": "win_battles", "required": 1.5}}), "fractional required"],
		[_mission({"objective": {"type": "win_battles", "required": "2"}}), "string required"],
		[_mission({"objective": {"type": "win_battles", "required": true}}), "bool required"],
		[_mission({"objective": {"type": "win_battles", "required": 100001}}), "required above max"],
		[_mission({"objective": {"type": "win_battles", "required": 2147483648}}), "required beyond int32"],
		[_mission({"objective": {"type": "summon_heroes", "required": 0}}), "summon_heroes required zero"],
		[_mission({"objective": {"type": "summon_heroes", "required": -1}}), "summon_heroes negative required"],
		[_mission({"objective": {"type": "party_size", "required": 0}}), "party_size required zero"],
		[_mission({"objective": {"type": "party_size", "required": 1.5}}), "party_size fractional required"],
		[_mission({"objective": {"type": "party_size", "required": "3"}}), "party_size string required"],
		[_mission({"objective": {"type": "party_size", "required": true}}), "party_size bool required"],
		[_mission({"objective": {"type": "party_size", "required": 100001}}), "party_size required above max"]
	]
	for case in cases:
		var result := _load_mission(case[0])
		_check((result["missions"] as Array).is_empty() and not String(result["error"]).is_empty(), "objective: rejects %s" % String(case[1]))

func _test_invalid_rewards() -> void:
	var cases: Array = [
		[_mission({"rewards": "gold"}), "rewards not object"],
		[_mission({"rewards": {}}), "missing gold"],
		[_mission({"rewards": {"gold": 10, "xp": 5}}), "unknown reward field"],
		[_mission({"rewards": {"gold": -1}}), "negative gold"],
		[_mission({"rewards": {"gold": 1.5}}), "fractional gold"],
		[_mission({"rewards": {"gold": "10"}}), "string gold"],
		[_mission({"rewards": {"gold": true}}), "bool gold"],
		[_mission({"rewards": {"gold": 2147483648}}), "gold beyond int32"]
	]
	for case in cases:
		var result := _load_mission(case[0])
		_check((result["missions"] as Array).is_empty() and not String(result["error"]).is_empty(), "rewards: rejects %s" % String(case[1]))

func _test_valid_variants() -> void:
	var result := _load_mission(_mission({
		"id": "  mission_trim  ",
		"title": "  Заголовок  ",
		"description": "  Описание  ",
		"objective": {"type": "  reach_floor  ", "required": 100000.0},
		"rewards": {"gold": 0.0}
	}))
	_check(String(result["error"]).is_empty(), "valid: trimmed mission accepted")
	var missions: Array = result["missions"]
	_check(missions.size() == 1, "valid: one mission")
	if missions.size() == 1:
		var mission: Dictionary = missions[0]
		_check(String(mission.get("id", "")) == "mission_trim", "valid: id trimmed")
		_check(String(mission.get("title", "")) == "Заголовок", "valid: title trimmed")
		_check(String(mission.get("description", "")) == "Описание", "valid: description trimmed")
		var objective: Dictionary = mission.get("objective", {})
		_check(String(objective.get("type", "")) == "reach_floor", "valid: objective type trimmed")
		_check(int(objective.get("required", 0)) == 100000 and typeof(objective.get("required", null)) == TYPE_INT, "valid: integral float required normalized to int")
		var rewards: Dictionary = mission.get("rewards", {})
		_check(int(rewards.get("gold", -1)) == 0 and typeof(rewards.get("gold", null)) == TYPE_INT, "valid: zero gold allowed and normalized to int")
	for objective_type in ["win_battles", "reach_floor", "guild_days", "explore_successes", "summon_heroes", "party_size"]:
		var typed := _load_mission(_mission({"objective": {"type": objective_type, "required": 1}}))
		_check((typed["missions"] as Array).size() == 1 and String(typed["error"]).is_empty(), "valid: objective type %s accepted" % objective_type)
