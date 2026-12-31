extends SceneTree

const BattleRulesLoader = preload("res://scripts/infrastructure/battle_rules_loader.gd")

const TEST_DIR := "user://content_tests"
const TEST_PATH := "user://content_tests/battle_rules_case.json"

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
	print("\nBattleRulesLoader tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_real_rules_file()
	_test_missing_file()
	_test_invalid_cases()
	_test_custom_rules_are_normalized()
	_test_fallback_rules()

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
		if file_name.begins_with("battle_rules_case.json"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + file_name))

func _write_case(payload: Variant) -> bool:
	_cleanup()
	var file := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	if file == null:
		_failed += 1
		printerr("FAIL: unable to write battle rules test file")
		return false
	file.store_string(JSON.stringify(payload))
	file.close()
	return true

func _valid_rules() -> Dictionary:
	return {
		"schema_version": 1,
		"turn_interval": 0.85,
		"max_advance_delta": 1.0,
		"max_rounds_per_advance": 4,
		"hero_damage_spread": 3,
		"enemy_damage_spread": 2,
		"enemy_count_base": 3,
		"enemy_count_floor_divisor": 3,
		"enemy_count_max": 6,
		"enemy_hp_base": 55,
		"enemy_hp_per_floor": 11,
		"enemy_hp_per_index": 8,
		"enemy_attack_base": 8,
		"enemy_attack_per_floor": 1,
		"enemy_defense_base": 2,
		"enemy_defense_per_floor": 1,
		"enemy_names": ["Пещерный зверь", "Теневой охотник", "Страж руин"],
		"reward_base_gold": 30,
		"reward_gold_per_floor": 5,
		"reward_base_xp": 80,
		"reward_xp_per_floor": 30,
		"rpg_abilities_enabled": true,
		"rpg_equipment_enabled": true,
		"rpg_consumables_enabled": true,
		"rpg_critical_enabled": true,
		"rpg_spells_enabled": true,
		"rpg_attack_rolls_enabled": true,
		"rpg_conditions_enabled": true,
		"rpg_saving_throws_enabled": true
	}

func _test_real_rules_file() -> void:
	var loader = BattleRulesLoader.new()
	var rules: Dictionary = loader.load_rules()
	_check(not rules.is_empty(), "real rules: loaded")
	_check(loader.last_error.is_empty(), "real rules: no error")
	_check(int(rules.get("schema_version", 0)) == 1, "real rules: schema version 1")
	_check(is_equal_approx(float(rules.get("turn_interval", 0.0)), 0.85), "real rules: turn_interval")
	_check(int(rules.get("enemy_count_base", 0)) == 3, "real rules: enemy count base")
	_check(int(rules.get("reward_base_gold", 0)) == 30, "real rules: reward base gold")
	_check(int(rules.get("reward_gold_per_floor", 0)) == 5, "real rules: reward per floor")
	# Одиночный старт (этап 37): XP-награда поднята (100 + 45×этаж), чтобы
	# призванные после рубежа герои догоняли отряд; максимум врагов — 5.
	_check(int(rules.get("reward_base_xp", 0)) == 100, "real rules: reward base xp 100")
	_check(int(rules.get("reward_xp_per_floor", 0)) == 45, "real rules: reward xp per floor 45")
	_check(int(rules.get("enemy_count_max", 0)) == 5, "real rules: enemy count max 5")
	# Сольные этажи 1..5 (data-driven).
	_check(int(rules.get("solo_floor_limit", 0)) == 5, "real rules: solo floor limit 5")
	_check(int(rules.get("solo_enemy_count", 0)) == 1, "real rules: solo enemy count 1")
	_check(int(rules.get("solo_enemy_hp_base", 0)) == 48, "real rules: solo enemy hp base 48")
	_check(int(rules.get("solo_enemy_hp_per_floor", 0)) == 16, "real rules: solo enemy hp per floor 16")
	_check(int(rules.get("solo_enemy_attack_base", 0)) == 7, "real rules: solo enemy attack base 7")
	_check(int(rules.get("solo_enemy_attack_per_floor", 0)) == 1, "real rules: solo enemy attack per floor 1")
	_check(int(rules.get("solo_enemy_defense_base", 0)) == 1, "real rules: solo enemy defense base 1")
	_check(int(rules.get("solo_enemy_defense_per_floor", 0)) == 1, "real rules: solo enemy defense per floor 1")
	_check(int(rules.get("solo_reward_gold_bonus", 0)) == 40, "real rules: solo reward gold bonus 40")
	_check(int(rules.get("solo_reward_xp_bonus", 0)) == 20, "real rules: solo reward xp bonus 20")
	# Балансовые проходы (этапы 17, 21, 27 и 37, docs/BALANCE_PASS.md): параметры врагов
	# зафиксированы (hp_per_floor 12→10→12→11→13, enemy_count_max 6→5 — группа 6+).
	_check(int(rules.get("enemy_attack_base", 0)) == 8, "real rules: enemy attack base 8")
	_check(int(rules.get("enemy_attack_per_floor", 0)) == 1, "real rules: enemy attack per floor 1")
	_check(int(rules.get("enemy_hp_per_floor", 0)) == 13, "real rules: enemy hp per floor 13")
	_check(typeof(rules.get("rpg_abilities_enabled", null)) == TYPE_BOOL and bool(rules.get("rpg_abilities_enabled", false)), "real rules: rpg abilities enabled bool")
	_check(typeof(rules.get("rpg_equipment_enabled", null)) == TYPE_BOOL and bool(rules.get("rpg_equipment_enabled", false)), "real rules: rpg equipment enabled bool")
	_check(typeof(rules.get("rpg_consumables_enabled", null)) == TYPE_BOOL and bool(rules.get("rpg_consumables_enabled", false)), "real rules: rpg consumables enabled bool")
	_check(typeof(rules.get("rpg_critical_enabled", null)) == TYPE_BOOL and bool(rules.get("rpg_critical_enabled", false)), "real rules: rpg critical enabled bool")
	_check(typeof(rules.get("rpg_spells_enabled", null)) == TYPE_BOOL and bool(rules.get("rpg_spells_enabled", false)), "real rules: rpg spells enabled bool")
	_check(typeof(rules.get("rpg_attack_rolls_enabled", null)) == TYPE_BOOL and bool(rules.get("rpg_attack_rolls_enabled", false)), "real rules: rpg attack rolls enabled bool")
	_check(typeof(rules.get("rpg_conditions_enabled", null)) == TYPE_BOOL and bool(rules.get("rpg_conditions_enabled", false)), "real rules: rpg conditions enabled bool")
	_check(typeof(rules.get("rpg_saving_throws_enabled", null)) == TYPE_BOOL and bool(rules.get("rpg_saving_throws_enabled", false)), "real rules: rpg saving throws enabled bool")
	var names: Variant = rules.get("enemy_names", [])
	_check(typeof(names) == TYPE_ARRAY and (names as Array).size() == 3, "real rules: three enemy names")
	if typeof(names) == TYPE_ARRAY and (names as Array).size() == 3:
		_check(String((names as Array)[0]) == "Пещерный зверь", "real rules: first enemy name")

# Встроенные fallback-правила (используются при недоступном data/battle_rules.json)
# должны совпадать с актуальными данными, чтобы гейтинг/бой/награды не расходились.
func _test_fallback_rules() -> void:
	var loader = BattleRulesLoader.new()
	var loaded: Dictionary = loader.load_rules()
	var fallback: Dictionary = BattleRulesLoader.fallback_rules()
	_check(not fallback.is_empty(), "fallback rules: not empty")
	_check(fallback.size() == loaded.size(), "fallback rules: same key count as real data (%d vs %d)" % [fallback.size(), loaded.size()])
	var matches := true
	for key in loaded.keys():
		if not fallback.has(key) or JSON.stringify(fallback[key]) != JSON.stringify(loaded[key]):
			matches = false
			printerr("fallback rules mismatch: %s" % String(key))
	_check(matches, "fallback rules: values match data/battle_rules.json")
	fallback["solo_floor_limit"] = 99
	fallback["enemy_names"].append("Лишний враг")
	var fresh: Dictionary = BattleRulesLoader.fallback_rules()
	_check(int(fresh.get("solo_floor_limit", 0)) == 5, "fallback rules: fresh copy each call (solo limit)")
	_check((fresh.get("enemy_names", []) as Array).size() == 3, "fallback rules: fresh copy each call (names)")
	var mutation_error := ""
	for field in ["turn_interval", "hero_damage_spread", "enemy_count_max", "reward_base_xp", "rpg_abilities_enabled", "solo_floor_limit", "solo_reward_xp_bonus"]:
		if not fresh.has(field):
			mutation_error = field
	_check(mutation_error.is_empty(), "fallback rules: all required fields present")

func _test_missing_file() -> void:
	var loader = BattleRulesLoader.new()
	var rules: Dictionary = loader.load_rules("user://content_tests/missing_rules.json")
	_check(rules.is_empty(), "missing: empty result")
	_check(not loader.last_error.is_empty(), "missing: error reported")

func _test_invalid_cases() -> void:
	var loader = BattleRulesLoader.new()
	var cases: Array[Dictionary] = []
	cases.append({"name": "root array", "payload": [_valid_rules()]})
	var wrong_version := _valid_rules()
	wrong_version["schema_version"] = 2
	cases.append({"name": "unsupported version", "payload": wrong_version})
	var no_version := _valid_rules()
	no_version.erase("schema_version")
	cases.append({"name": "missing version", "payload": no_version})
	var no_turn_interval := _valid_rules()
	no_turn_interval.erase("turn_interval")
	cases.append({"name": "missing turn_interval", "payload": no_turn_interval})
	var zero_turn_interval := _valid_rules()
	zero_turn_interval["turn_interval"] = 0
	cases.append({"name": "zero turn_interval", "payload": zero_turn_interval})
	var zero_rounds := _valid_rules()
	zero_rounds["max_rounds_per_advance"] = 0
	cases.append({"name": "zero max rounds", "payload": zero_rounds})
	var string_count := _valid_rules()
	string_count["enemy_count_base"] = "3"
	cases.append({"name": "string enemy count", "payload": string_count})
	var zero_hp := _valid_rules()
	zero_hp["enemy_hp_base"] = 0
	cases.append({"name": "zero hp base", "payload": zero_hp})
	var zero_defense_scale := _valid_rules()
	zero_defense_scale["enemy_defense_per_floor"] = 0
	cases.append({"name": "zero defense scale", "payload": zero_defense_scale})
	var negative_reward := _valid_rules()
	negative_reward["reward_base_gold"] = -1
	cases.append({"name": "negative reward", "payload": negative_reward})
	var missing_xp := _valid_rules()
	missing_xp.erase("reward_base_xp")
	cases.append({"name": "missing reward_base_xp", "payload": missing_xp})
	var negative_xp := _valid_rules()
	negative_xp["reward_xp_per_floor"] = -1
	cases.append({"name": "negative reward_xp_per_floor", "payload": negative_xp})
	var fractional_xp := _valid_rules()
	fractional_xp["reward_base_xp"] = 60.5
	cases.append({"name": "fractional reward_base_xp", "payload": fractional_xp})
	var missing_rpg_flag := _valid_rules()
	missing_rpg_flag.erase("rpg_abilities_enabled")
	cases.append({"name": "missing rpg_abilities_enabled", "payload": missing_rpg_flag})
	var non_bool_rpg_flag := _valid_rules()
	non_bool_rpg_flag["rpg_abilities_enabled"] = "yes"
	cases.append({"name": "non-bool rpg_abilities_enabled", "payload": non_bool_rpg_flag})
	var missing_equipment_flag := _valid_rules()
	missing_equipment_flag.erase("rpg_equipment_enabled")
	cases.append({"name": "missing rpg_equipment_enabled", "payload": missing_equipment_flag})
	var non_bool_equipment_flag := _valid_rules()
	non_bool_equipment_flag["rpg_equipment_enabled"] = 1
	cases.append({"name": "non-bool rpg_equipment_enabled", "payload": non_bool_equipment_flag})
	var missing_consumables_flag := _valid_rules()
	missing_consumables_flag.erase("rpg_consumables_enabled")
	cases.append({"name": "missing rpg_consumables_enabled", "payload": missing_consumables_flag})
	var non_bool_consumables_flag := _valid_rules()
	non_bool_consumables_flag["rpg_consumables_enabled"] = "true"
	cases.append({"name": "non-bool rpg_consumables_enabled", "payload": non_bool_consumables_flag})
	var missing_critical_flag := _valid_rules()
	missing_critical_flag.erase("rpg_critical_enabled")
	cases.append({"name": "missing rpg_critical_enabled", "payload": missing_critical_flag})
	var non_bool_critical_flag := _valid_rules()
	non_bool_critical_flag["rpg_critical_enabled"] = 1
	cases.append({"name": "non-bool rpg_critical_enabled", "payload": non_bool_critical_flag})
	var missing_spells_flag := _valid_rules()
	missing_spells_flag.erase("rpg_spells_enabled")
	cases.append({"name": "missing rpg_spells_enabled", "payload": missing_spells_flag})
	var non_bool_spells_flag := _valid_rules()
	non_bool_spells_flag["rpg_spells_enabled"] = "yes"
	cases.append({"name": "non-bool rpg_spells_enabled", "payload": non_bool_spells_flag})
	var missing_attack_rolls_flag := _valid_rules()
	missing_attack_rolls_flag.erase("rpg_attack_rolls_enabled")
	cases.append({"name": "missing rpg_attack_rolls_enabled", "payload": missing_attack_rolls_flag})
	var non_bool_attack_rolls_flag := _valid_rules()
	non_bool_attack_rolls_flag["rpg_attack_rolls_enabled"] = 1
	cases.append({"name": "non-bool rpg_attack_rolls_enabled", "payload": non_bool_attack_rolls_flag})
	var missing_conditions_flag := _valid_rules()
	missing_conditions_flag.erase("rpg_conditions_enabled")
	cases.append({"name": "missing rpg_conditions_enabled", "payload": missing_conditions_flag})
	var non_bool_conditions_flag := _valid_rules()
	non_bool_conditions_flag["rpg_conditions_enabled"] = "yes"
	cases.append({"name": "non-bool rpg_conditions_enabled", "payload": non_bool_conditions_flag})
	var missing_saves_flag := _valid_rules()
	missing_saves_flag.erase("rpg_saving_throws_enabled")
	cases.append({"name": "missing rpg_saving_throws_enabled", "payload": missing_saves_flag})
	var non_bool_saves_flag := _valid_rules()
	non_bool_saves_flag["rpg_saving_throws_enabled"] = 1
	cases.append({"name": "non-bool rpg_saving_throws_enabled", "payload": non_bool_saves_flag})
	var no_names := _valid_rules()
	no_names.erase("enemy_names")
	cases.append({"name": "missing enemy names", "payload": no_names})
	var empty_names := _valid_rules()
	empty_names["enemy_names"] = []
	cases.append({"name": "empty enemy names", "payload": empty_names})
	var blank_name := _valid_rules()
	blank_name["enemy_names"] = ["Враг", "  "]
	cases.append({"name": "blank enemy name", "payload": blank_name})
	var wrong_names := _valid_rules()
	wrong_names["enemy_names"] = "Враг"
	cases.append({"name": "enemy names not array", "payload": wrong_names})
	# Необязательные поля сольного режима: при наличии проверяются строго.
	var negative_solo_limit := _valid_rules()
	negative_solo_limit["solo_floor_limit"] = -1
	cases.append({"name": "negative solo_floor_limit", "payload": negative_solo_limit})
	var fractional_solo_count := _valid_rules()
	fractional_solo_count["solo_enemy_count"] = 1.5
	cases.append({"name": "fractional solo_enemy_count", "payload": fractional_solo_count})
	var zero_solo_count := _valid_rules()
	zero_solo_count["solo_enemy_count"] = 0
	cases.append({"name": "zero solo_enemy_count", "payload": zero_solo_count})
	var string_solo_bonus := _valid_rules()
	string_solo_bonus["solo_reward_gold_bonus"] = "40"
	cases.append({"name": "string solo_reward_gold_bonus", "payload": string_solo_bonus})
	var negative_solo_bonus := _valid_rules()
	negative_solo_bonus["solo_reward_xp_bonus"] = -5
	cases.append({"name": "negative solo_reward_xp_bonus", "payload": negative_solo_bonus})
	for test_case in cases:
		if not _write_case(test_case["payload"]):
			continue
		var rules: Dictionary = loader.load_rules(TEST_PATH)
		var case_name := String(test_case["name"])
		_check(rules.is_empty(), "invalid (%s): empty result" % case_name)
		_check(not loader.last_error.is_empty(), "invalid (%s): error reported" % case_name)

func _test_custom_rules_are_normalized() -> void:
	var payload := _valid_rules()
	payload["turn_interval"] = 0.5
	payload["max_rounds_per_advance"] = 1.0
	payload["enemy_names"] = [" Тестовый враг "]
	payload["rpg_abilities_enabled"] = false
	payload["rpg_equipment_enabled"] = false
	payload["rpg_consumables_enabled"] = false
	payload["rpg_critical_enabled"] = false
	payload["rpg_spells_enabled"] = false
	payload["rpg_attack_rolls_enabled"] = false
	payload["rpg_conditions_enabled"] = false
	payload["rpg_saving_throws_enabled"] = false
	if not _write_case(payload):
		return
	var loader = BattleRulesLoader.new()
	var rules: Dictionary = loader.load_rules(TEST_PATH)
	_check(not rules.is_empty(), "custom: loaded")
	_check(loader.last_error.is_empty(), "custom: no error")
	_check(typeof(rules.get("rpg_abilities_enabled", null)) == TYPE_BOOL and not bool(rules.get("rpg_abilities_enabled", true)), "custom: rpg abilities flag false preserved")
	_check(typeof(rules.get("rpg_equipment_enabled", null)) == TYPE_BOOL and not bool(rules.get("rpg_equipment_enabled", true)), "custom: rpg equipment flag false preserved")
	_check(typeof(rules.get("rpg_consumables_enabled", null)) == TYPE_BOOL and not bool(rules.get("rpg_consumables_enabled", true)), "custom: rpg consumables flag false preserved")
	_check(typeof(rules.get("rpg_critical_enabled", null)) == TYPE_BOOL and not bool(rules.get("rpg_critical_enabled", true)), "custom: rpg critical flag false preserved")
	_check(typeof(rules.get("rpg_spells_enabled", null)) == TYPE_BOOL and not bool(rules.get("rpg_spells_enabled", true)), "custom: rpg spells flag false preserved")
	_check(typeof(rules.get("rpg_attack_rolls_enabled", null)) == TYPE_BOOL and not bool(rules.get("rpg_attack_rolls_enabled", true)), "custom: rpg attack rolls flag false preserved")
	_check(typeof(rules.get("rpg_conditions_enabled", null)) == TYPE_BOOL and not bool(rules.get("rpg_conditions_enabled", true)), "custom: rpg conditions flag false preserved")
	_check(typeof(rules.get("rpg_saving_throws_enabled", null)) == TYPE_BOOL and not bool(rules.get("rpg_saving_throws_enabled", true)), "custom: rpg saving throws flag false preserved")
	_check(is_equal_approx(float(rules.get("turn_interval", 0.0)), 0.5), "custom: float rule")
	_check(typeof(rules.get("max_rounds_per_advance")) == TYPE_INT and int(rules.get("max_rounds_per_advance", 0)) == 1, "custom: integral float normalized")
	var names: Variant = rules.get("enemy_names", [])
	_check(typeof(names) == TYPE_ARRAY and (names as Array).size() == 1 and String((names as Array)[0]) == "Тестовый враг", "custom: enemy name trimmed")
	# Старые пользовательские правила без полей сольного режима получают
	# безопасные значения по умолчанию: сольный режим выключен.
	_check(int(rules.get("solo_floor_limit", -1)) == 0, "custom: missing solo_floor_limit defaults to 0")
	_check(int(rules.get("solo_enemy_count", 0)) == 1, "custom: missing solo_enemy_count defaults to 1")
	_check(int(rules.get("solo_enemy_hp_base", 0)) == 55, "custom: missing solo_enemy_hp_base defaults to 55")
	_check(int(rules.get("solo_enemy_hp_per_floor", 0)) == 11, "custom: missing solo_enemy_hp_per_floor defaults to 11")
	_check(int(rules.get("solo_reward_gold_bonus", -1)) == 0, "custom: missing solo_reward_gold_bonus defaults to 0")
	_check(int(rules.get("solo_reward_xp_bonus", -1)) == 0, "custom: missing solo_reward_xp_bonus defaults to 0")
	# Явные значения сольного режима сохраняются и нормализуются (int float).
	var solo_payload := _valid_rules()
	solo_payload["solo_floor_limit"] = 3.0
	solo_payload["solo_enemy_count"] = 2
	solo_payload["solo_reward_gold_bonus"] = 15
	if _write_case(solo_payload):
		var solo_rules: Dictionary = loader.load_rules(TEST_PATH)
		_check(not solo_rules.is_empty(), "custom solo: loaded")
		_check(typeof(solo_rules.get("solo_floor_limit")) == TYPE_INT and int(solo_rules.get("solo_floor_limit", 0)) == 3, "custom solo: integral float normalized")
		_check(int(solo_rules.get("solo_enemy_count", 0)) == 2, "custom solo: explicit count kept")
		_check(int(solo_rules.get("solo_reward_gold_bonus", 0)) == 15, "custom solo: explicit bonus kept")
