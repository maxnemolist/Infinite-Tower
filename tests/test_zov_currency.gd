extends SceneTree
## Этап N3a: валюта «Печати Зова» (zov_seals).
## Проверяет: data/zov_economy.json (загрузчик), начисления (туториал, первое
## прохождение этажа 1), обмен золота на Печати (курс, атомарность, отказы),
## сохранение v3 (секция zov), дефолты для старых v2/v3-сейвов, строгую
## валидацию, лимиты и отсутствие потерь при миграции.

const DATA_PATH := "res://data/zov_economy.json"
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")
const SaveMigrations = preload("res://scripts/infrastructure/save_migrations.gd")
const ZovEconomyLoader = preload("res://scripts/infrastructure/zov_economy_loader.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const SaveApplier = preload("res://scripts/application/save_applier.gd")

const TEST_DIR := "user://zov_currency_tests"
const SAVE_PATH := "user://zov_currency_tests/save.json"
const RAW_PATH := "user://zov_currency_tests/raw.json"

var _passed := 0
var _failed := 0

func _init() -> void:
	_run_tests()
	print("\nZov currency tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _run_tests() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	_cleanup()
	_test_economy_config()
	_test_fresh_defaults()
	_test_exchange_gold()
	_test_tutorial_reward()
	_test_floor_first_clear_reward()
	_test_save_roundtrip()
	_test_old_saves_defaults()
	_test_strict_validation()
	_test_migrations_add_zov()
	_cleanup()

func _cleanup() -> void:
	var dir := DirAccess.open(TEST_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + String(file_name)))

func _new_session(path: String = ""):
	var GameSessionScript = load("res://scripts/application/game_session.gd")
	# Изолированный путь: тесты никогда не читают/не пишут основной сейв игры.
	if path.is_empty():
		path = "user://zov_currency_tests/new_game.json"
	var session = GameSessionScript.new(path)
	session.new_game_seed = 424242
	session.load_or_create()
	return session

func _test_economy_config() -> void:
	var loader = ZovEconomyLoader.new()
	var economy: Dictionary = loader.load_economy()
	_check(not economy.is_empty() and String(loader.last_error) == "", "config: data/zov_economy.json loads clean (%s)" % String(loader.last_error))
	var seals: Dictionary = economy.get("seals", {})
	_check(int(seals.get("exchange_gold_cost", 0)) == 100 and int(seals.get("exchange_seals_gain", 0)) == 10, "config: gold exchange rate 100 -> 10")
	_check(int(seals.get("tutorial_reward", 0)) == 150, "config: tutorial reward 150 seals (enough for one pull)")
	_check(int(seals.get("floor_first_clear_reward", 0)) == 50, "config: floor first-clear reward 50 seals documented")
	var summon: Dictionary = economy.get("summon", {})
	_check(String(summon.get("id", "")) == "banner_zov_call" and int(summon.get("single_cost", 0)) == 100 and int(summon.get("multi_cost", 0)) == 900 and int(summon.get("multi_count", 0)) == 10, "config: unified summon costs 100 / 900 x10")
	var sparks_cfg: Dictionary = economy.get("sparks", {})
	_check(int(sparks_cfg.get("invest_cost", 0)) == 5 and int(sparks_cfg.get("invest_xp", 0)) == 60, "config: spark invest 5 -> 60 xp")
	_check(String(economy.get("tutorial", {}).get("floor_id", "")) == "tutorial_floor", "config: tutorial floor id")
	_check(SaveMigrations.LATEST_SCHEMA_VERSION == 3, "config: save schema stays v3")
	# Загрузчик отвергает отсутствующий файл и битый файл (ошибка не кэшируется).
	var missing: Dictionary = loader.load_economy("res://data/does_not_exist_zov.json")
	_check(missing.is_empty() and not String(loader.last_error).is_empty(), "config: missing file reported")
	# Аудит M3: нулевые таблицы редкостей/искр отклоняются уже загрузчиком.
	var raw_config: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	var zero_rates: Dictionary = (raw_config as Dictionary).duplicate(true)
	(zero_rates["summon"] as Dictionary)["rarity_rates"] = {"N": 0, "R": 0, "SR": 0, "SSR": 0}
	var zero_rates_path := "user://zov_currency_tests/zero_rates.json"
	var writer := FileAccess.open(zero_rates_path, FileAccess.WRITE)
	writer.store_string(JSON.stringify(zero_rates, "\t"))
	writer.close()
	var rejected_rates: Dictionary = loader.load_economy(zero_rates_path)
	_check(rejected_rates.is_empty() and String(loader.last_error).contains("rarity_rates"), "config: zero rarity_rates rejected by loader (%s)" % String(loader.last_error))
	var zero_sparks: Dictionary = (raw_config as Dictionary).duplicate(true)
	(zero_sparks["summon"] as Dictionary)["sparks_by_rarity"] = {"N": 0, "R": 0, "SR": 0, "SSR": 0}
	var zero_sparks_path := "user://zov_currency_tests/zero_sparks.json"
	var writer2 := FileAccess.open(zero_sparks_path, FileAccess.WRITE)
	writer2.store_string(JSON.stringify(zero_sparks, "\t"))
	writer2.close()
	var rejected_sparks: Dictionary = loader.load_economy(zero_sparks_path)
	_check(rejected_sparks.is_empty() and String(loader.last_error).contains("sparks_by_rarity"), "config: zero sparks_by_rarity rejected by loader (%s)" % String(loader.last_error))
	var bad_units: Dictionary = (raw_config as Dictionary).duplicate(true)
	(bad_units["seals"] as Dictionary)["exchange_gold_cost"] = 0
	var bad_units_path := "user://zov_currency_tests/bad_units.json"
	var writer3 := FileAccess.open(bad_units_path, FileAccess.WRITE)
	writer3.store_string(JSON.stringify(bad_units, "\t"))
	writer3.close()
	_check(loader.load_economy(bad_units_path).is_empty() and String(loader.last_error).contains("курс обмена"), "config: zero exchange rate rejected by loader (%s)" % String(loader.last_error))

func _test_fresh_defaults() -> void:
	var session = _new_session()
	_check(session.zov_seals == 0, "fresh: zov_seals default 0")
	_check(session.character_sparks.is_empty(), "fresh: sparks default empty")
	_check(int(session.zov_summon_state.get("total_pulls", -1)) == 0 and int(session.zov_summon_state.get("pulls_since_sr_plus", -1)) == 0 and int(session.zov_summon_state.get("pulls_since_ssr", -1)) == 0, "fresh: unified summon state defaults")
	_check(session.tutorial_done == false, "fresh: tutorial_done false for new game")
	_check(session.gold == 100, "fresh: gold 100 unchanged")
	var status: Dictionary = session.get_zov_status()
	_check(int(status.get("seals", -1)) == 0 and bool(status.get("tutorial_done", true)) == false, "fresh: zov status reflects state")

func _test_exchange_gold() -> void:
	var session = _new_session()
	session.solo_start = false
	session.tutorial_done = true
	session.gold = 100
	var result: Dictionary = session.exchange_gold_for_seals(1)
	_check(bool(result.get("ok", false)) and int(result.get("gold_cost", 0)) == 100 and int(result.get("seals_gain", 0)) == 10, "exchange: 100 gold -> 10 seals (%s)" % String(result.get("reason", "")))
	_check(session.gold == 0 and session.zov_seals == 10 and int(result.get("gold_before", -1)) == 100 and int(result.get("gold_after", -1)) == 0 and int(result.get("seals_after", -1)) == 10, "exchange: balances applied")
	# Нехватка золота: атомарный отказ, состояние не меняется.
	var failed: Dictionary = session.exchange_gold_for_seals(1)
	_check(not bool(failed.get("ok", true)) and String(failed.get("reason", "")) == "not_enough_gold", "exchange: not_enough_gold reason")
	_check(session.gold == 0 and session.zov_seals == 10, "exchange: failure leaves balances unchanged")
	# Неверное количество единиц обмена.
	session.gold = 500
	var zero: Dictionary = session.exchange_gold_for_seals(0)
	var negative: Dictionary = session.exchange_gold_for_seals(-3)
	var huge: Dictionary = session.exchange_gold_for_seals(1001)
	_check(String(zero.get("reason", "")) == "invalid_units" and String(negative.get("reason", "")) == "invalid_units" and String(huge.get("reason", "")) == "invalid_units", "exchange: invalid units rejected")
	_check(session.gold == 500 and session.zov_seals == 10, "exchange: invalid units leave balances unchanged")
	# Кратный обмен: 250 золота → 2 единицы → 200 золота, 20 Печатей.
	session.gold = 250
	var multi: Dictionary = session.exchange_gold_for_seals(2)
	_check(bool(multi.get("ok", false)) and session.gold == 50 and session.zov_seals == 30, "exchange: 2 units cost 200 gold, give 20 seals (gold=%d seals=%d)" % [session.gold, session.zov_seals])
	# Нехватка золота на 2 единицы при 150 золота.
	session.gold = 150
	var short: Dictionary = session.exchange_gold_for_seals(2)
	_check(String(short.get("reason", "")) == "not_enough_gold" and session.gold == 150 and session.zov_seals == 30, "exchange: partial gold not enough is atomic refusal")
	# Предел Печатей: переполнение отклоняется без списания золота.
	session.gold = 100
	session.zov_seals = 2147483647 - 5
	var overflow: Dictionary = session.exchange_gold_for_seals(1)
	_check(String(overflow.get("reason", "")) == "seals_limit" and session.gold == 100 and session.zov_seals == 2147483647 - 5, "exchange: seals_limit overflow atomic")
	# Обмен доступен и до обучения (это перевод валюты, не призыв).
	session.zov_seals = 0
	session.gold = 100
	session.tutorial_done = false
	var pre_tutorial: Dictionary = session.exchange_gold_for_seals(1)
	_check(bool(pre_tutorial.get("ok", false)) and session.zov_seals == 10, "exchange: currency transfer itself is not tutorial-gated")
	# Нет обратного обмена: золото не начисляется из Печатей.
	_check(not session.has_method("exchange_seals_for_gold"), "exchange: no reverse exchange API")

func _test_tutorial_reward() -> void:
	var session = _new_session()
	_check(session.is_solo_phase() and session.is_guild_locked(), "tutorial: fresh new game starts in solo phase (guild locked)")
	var view_before: Dictionary = session.get_tutorial_view()
	_check(bool(view_before.get("pending", false)) and int(view_before.get("reward_seals", 0)) == 150 and String(view_before.get("floor_id", "")) == "tutorial_floor", "tutorial: view pending with 150 reward")
	_check(not bool(session.get_floor_access("floor_001").get("allowed", true)), "tutorial: floor_001 locked before tutorial")
	_check(bool(session.get_floor_access("tutorial_floor").get("allowed", false)), "tutorial: tutorial floor always allowed")
	_check(bool(session.get_floor_access("camp_foothold").get("allowed", false)), "tutorial: camp always allowed")
	var completed: Dictionary = session.complete_tutorial()
	_check(bool(completed.get("ok", false)) and int(completed.get("reward_seals", 0)) == 150, "tutorial: complete grants 150 seals")
	_check(session.zov_seals == 150 and session.tutorial_done == true and int(completed.get("seals_after", -1)) == 150, "tutorial: seals and flag applied")
	_check(session.solo_start == false and not session.is_guild_locked() and not session.is_solo_phase(), "tutorial: completion opens guild hub (solo lock cleared)")
	_check(bool(session.get_floor_access("floor_001").get("allowed", false)), "tutorial: floor_001 unlocked after tutorial")
	_check(not bool(session.get_tutorial_view().get("pending", true)) and bool(session.get_tutorial_view().get("done", false)), "tutorial: view done")
	# Повторное завершение не начисляет награду дважды.
	var again: Dictionary = session.complete_tutorial()
	_check(not bool(again.get("ok", true)) and String(again.get("reason", "")) == "already_done" and session.zov_seals == 150, "tutorial: second completion rejected (no double reward)")
	# Предел Печатей: награда не применяется частично.
	var limit_session = _new_session()
	limit_session.zov_seals = 2147483647 - 10
	var limit_result: Dictionary = limit_session.complete_tutorial()
	_check(String(limit_result.get("reason", "")) == "seals_limit" and limit_session.tutorial_done == false and limit_session.zov_seals == 2147483647 - 10, "tutorial: seals_limit is atomic (tutorial stays pending)")

func _test_floor_first_clear_reward() -> void:
	var session = _new_session()
	session.solo_start = false
	session.tutorial_done = true
	var before_seals: int = session.zov_seals
	var before_gold: int = session.gold
	var reward: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_floor_clear")
	_check(bool(reward.get("ok", false)) and int(reward.get("seals", 0)) == 50, "floor clear: reward grants 50 seals (%s)" % String(reward.get("reason", "")))
	_check(session.zov_seals == before_seals + 50 and session.gold == before_gold + 25, "floor clear: seals (+50) and gold (+25) applied")
	_check(String(reward.get("message", "")).contains("Печатей Зова"), "floor clear: message mentions seals (%s)" % String(reward.get("message", "")))
	var again: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_floor_clear")
	_check(String(again.get("reason", "")) == "already_claimed" and session.zov_seals == before_seals + 50, "floor clear: already_claimed does not grant seals twice")
	# Предел Печатей: награда отклоняется, флаги/золото не применяются.
	session.zov_seals = 2147483647 - 1
	var gold_before_limit: int = session.gold
	var limit_reward: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_guardian")
	_check(bool(limit_reward.get("ok", false)), "floor rewards without seals still work at seals limit (guardian has no seals entry)")
	_check(session.gold > gold_before_limit, "floor rewards without seals: gold applied")

func _test_save_roundtrip() -> void:
	var session = _new_session(SAVE_PATH)
	session.solo_start = false
	session.tutorial_done = true
	session.zov_seals = 123
	session.character_sparks = {"g101": 15, "cit_marfa": 7}
	session.zov_summon_state = {"total_pulls": 7, "pulls_since_sr_plus": 3, "pulls_since_ssr": 5}
	_check(session.save_progress(), "save: save_progress ok")
	var text := FileAccess.get_file_as_string(SAVE_PATH)
	_check(text.contains("\"zov\"") and text.contains("\"tutorial_done\": true"), "save: v3 file contains zov section and tutorial_done")
	var loaded = _new_session(SAVE_PATH)
	_check(loaded.zov_seals == 123, "load: zov_seals restored (%d)" % loaded.zov_seals)
	_check(int(loaded.character_sparks.get("g101", 0)) == 15 and int(loaded.character_sparks.get("cit_marfa", 0)) == 7, "load: sparks restored")
	_check(int(loaded.zov_summon_state.get("total_pulls", 0)) == 7 and int(loaded.zov_summon_state.get("pulls_since_sr_plus", 0)) == 3 and int(loaded.zov_summon_state.get("pulls_since_ssr", 0)) == 5, "load: summon pity state restored")
	_check(loaded.tutorial_done == true and loaded.solo_start == false, "load: tutorial_done true restored")
	# Fresh new game (tutorial not done) saves tutorial_done false and reloads it.
	var fresh = _new_session(RAW_PATH)
	fresh.zov_seals = 0
	_check(fresh.save_progress(), "save: fresh session saved")
	var fresh_text := FileAccess.get_file_as_string(RAW_PATH)
	_check(fresh_text.contains("\"tutorial_done\": false"), "save: fresh new game stores tutorial_done false")
	var fresh_loaded = _new_session(RAW_PATH)
	_check(fresh_loaded.tutorial_done == false and fresh_loaded.get_floor_access("floor_001").get("allowed", true) == false, "load: fresh tutorial_done false survives reload")

func _test_old_saves_defaults() -> void:
	# Старый v2-сейв (12 полей) мигрирует в v3 и получает zov-дефолты + tutorial_done=true.
	# Пишем именно сырой v2-файл (schema_version 2, без v3-секций), чтобы проверить
	# реальную цепочку 2→3 + загрузку через GameSession.
	var party: Array[Dictionary] = HeroContentLoader.new().load_starting_party()
	var raw_v2 := {
		"version": 1, "schema_version": 2,
		"profile_id": "local-profile", "revision": 1, "base_revision": 0,
		"client_id": "local-client", "operation_id": "op-old-v2",
		"updated_at": "2026-01-01T00:00:00",
		"heroes": party, "reserve": [], "floor": 3, "gold": 250, "guild_time": 2,
		"starter_seed": 0, "solo_start": false
	}
	var v2_writer := FileAccess.open(RAW_PATH, FileAccess.WRITE)
	v2_writer.store_string(JSON.stringify(raw_v2, "\t"))
	v2_writer.close()
	var legacy = _new_session(RAW_PATH)
	_check(legacy.heroes.size() == 4 and legacy.reserve.size() == 1 and legacy.gold == 250 and legacy.floor_number == 3, "old v2: heroes/5th-to-reserve/progress loaded after 2->3 (%d/%d, gold %d)" % [legacy.heroes.size(), legacy.reserve.size(), legacy.gold])
	_check(legacy.tutorial_done == true, "old v2: tutorial_done defaults true (not blocked)")
	_check(legacy.zov_seals == 0 and legacy.character_sparks.is_empty(), "old v2: zov defaults zero/empty")
	_check(bool(legacy.get_floor_access("floor_001").get("allowed", false)), "old v2: floors not gated for old saves")
	# Текущий SaveManager тоже не теряет старую игру (v2-состояние → v3-файл с дефолтами).
	var manager = SaveManagerScript.new("user://zov_currency_tests/legacy_current.json")
	_check(manager.save_game({"heroes": party, "reserve": [], "floor": 3, "gold": 250, "guild_time": 2, "starter_seed": 0, "solo_start": false}), "old v2 (current writer): saved as v3 with defaults")
	var written_legacy = _new_session("user://zov_currency_tests/legacy_current.json")
	_check(written_legacy.tutorial_done == true and written_legacy.zov_seals == 0 and written_legacy.heroes.size() >= 1, "old v2 (current writer): loads with defaults, not blocked")
	# Старый v3-файл без полей zov/tutorial_done (записан прежней сборкой).
	var session = _new_session(SAVE_PATH)
	session.solo_start = false
	session.tutorial_done = true
	session.zov_seals = 40
	_check(session.save_progress(), "old v3: base v3 save written")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	_check(typeof(parsed) == TYPE_DICTIONARY, "old v3: saved JSON parsed")
	var stripped: Dictionary = (parsed as Dictionary).duplicate(true)
	stripped.erase("zov")
	stripped.erase("tutorial_done")
	var writer := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	writer.store_string(JSON.stringify(stripped, "\t"))
	writer.close()
	var loaded = _new_session(SAVE_PATH)
	_check(loaded.tutorial_done == true, "old v3 without tutorial_done: defaults true")
	_check(loaded.zov_seals == 0 and loaded.character_sparks.is_empty() and int(loaded.zov_summon_state.get("total_pulls", -1)) == 0, "old v3 without zov: defaults applied")
	_check(loaded.heroes.size() >= 1 and loaded.gold >= 0, "old v3 without zov: rest of save intact")
	# Частичный zov (только seals) — недостающие поля добираются дефолтами.
	var partial: Dictionary = (parsed as Dictionary).duplicate(true)
	partial["zov"] = {"seals": 77}
	partial.erase("tutorial_done")
	var writer2 := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	writer2.store_string(JSON.stringify(partial, "\t"))
	writer2.close()
	var partial_loaded = _new_session(SAVE_PATH)
	_check(partial_loaded.zov_seals == 77 and partial_loaded.character_sparks.is_empty() and int(partial_loaded.zov_summon_state.get("total_pulls", -1)) == 0 and partial_loaded.tutorial_done == true, "partial zov: seals kept, missing fields defaulted")

func _test_strict_validation() -> void:
	var session = _new_session(SAVE_PATH)
	session.solo_start = false
	session.tutorial_done = true
	_check(session.save_progress(), "validation: base save written")
	var base: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH)) as Dictionary).duplicate(true)
	var manager = SaveManagerScript.new("user://zov_currency_tests/invalid_save.json")
	var cases := [
		["zov.seals negative", {"zov": {"seals": -1}}],
		["zov.seals too big", {"zov": {"seals": 2147483648}}],
		["zov.seals string", {"zov": {"seals": "10"}}],
		["zov unknown field", {"zov": {"seals": 1, "gold": 5}}],
		["zov.sparks bad id", {"zov": {"sparks": {"Bad-Id": 5}}}],
		["zov.sparks negative", {"zov": {"sparks": {"g101": -5}}}],
		["zov.sparks too big", {"zov": {"sparks": {"g101": 1000001}}}],
		["zov.summon negative", {"zov": {"summon": {"total_pulls": -1}}}],
		["zov.summon unknown field", {"zov": {"summon": {"total_pulls": 1, "extra": 2}}}],
		["zov.summon non-object", {"zov": {"summon": []}}],
		["tutorial_done not bool", {"tutorial_done": "yes"}],
		["tutorial_done int", {"tutorial_done": 1}],
		["zov not object", {"zov": []}]
	]
	for raw_case in cases:
		var case_entry: Array = raw_case
		var candidate: Dictionary = base.duplicate(true)
		var patch: Dictionary = case_entry[1]
		for key in patch.keys():
			candidate[key] = patch[key]
		candidate["revision"] = int(base.get("revision", 0)) + 1
		candidate["operation_id"] = "op-invalid-%s" % String(case_entry[0])
		var ok: bool = manager.save_game(candidate)
		_check(not ok, "validation: rejects %s" % String(case_entry[0]))
	# Валидные граничные значения проходят.
	var valid_cases := [
		["seals max", {"zov": {"seals": 2147483647}}, "seals", 2147483647],
		["sparks max value", {"zov": {"sparks": {"g101": 1000000}}}, "sparks", 1000000],
		["tutorial_done false", {"tutorial_done": false}, "tutorial_done", false]
	]
	var index := 0
	for raw_case in valid_cases:
		index += 1
		var case_entry: Array = raw_case
		var candidate: Dictionary = base.duplicate(true)
		var patch: Dictionary = case_entry[1]
		for key in patch.keys():
			candidate[key] = patch[key]
		candidate["revision"] = int(base.get("revision", 0)) + 1
		candidate["operation_id"] = "op-valid-%d" % index
		_check(manager.save_game(candidate), "validation: accepts %s" % String(case_entry[0]))
		var loaded: Dictionary = manager.load_game()
		_check(not loaded.is_empty(), "validation: %s reloads" % String(case_entry[0]))
		if not loaded.is_empty():
			var field := String(case_entry[2])
			if field == "seals":
				_check(int((loaded.get("zov", {}) as Dictionary).get("seals", -1)) == int(case_entry[3]), "validation: %s roundtrip" % String(case_entry[0]))
			elif field == "sparks":
				_check(int(((loaded.get("zov", {}) as Dictionary).get("sparks", {}) as Dictionary).get("g101", -1)) == int(case_entry[3]), "validation: %s roundtrip" % String(case_entry[0]))
			else:
				_check(bool(loaded.get("tutorial_done", true)) == bool(case_entry[3]), "validation: %s roundtrip" % String(case_entry[0]))
	# Слишком много ключей искр (>512) отклоняется.
	var many_sparks := {}
	for i in range(513):
		many_sparks["char_%d" % i] = 1
	var many_candidate: Dictionary = base.duplicate(true)
	many_candidate["zov"] = {"seals": 0, "sparks": many_sparks, "summon": {"total_pulls": 0, "pulls_since_sr_plus": 0, "pulls_since_ssr": 0}}
	many_candidate["revision"] = int(base.get("revision", 0)) + 1
	many_candidate["operation_id"] = "op-many"
	_check(not manager.save_game(many_candidate), "validation: rejects >512 spark keys")

func _test_migrations_add_zov() -> void:
	var migrations = SaveMigrations.new()
	var raw := {"version": 1, "schema_version": 2, "floor": 2, "gold": 120, "heroes": [{"id": "h001"}]}
	var result: Dictionary = migrations.migrate(raw)
	_check(bool(result.get("ok", false)) and int(result.get("schema_version", 0)) == 3, "migration: v2 -> v3 still latest")
	var root: Dictionary = result["root"]
	_check(root.has("zov") and _same(root["zov"], SaveMigrations.default_zov_state()), "migration: v2 -> v3 adds default zov")
	_check(root.get("tutorial_done", null) == true, "migration: v2 -> v3 sets tutorial_done true")
	_check(not raw.has("zov"), "migration: input not mutated")
	var identity := {"version": 1, "schema_version": 3, "floor": 1, "gold": 100, "heroes": [{"id": "h001"}]}
	var identity_result: Dictionary = migrations.migrate(identity)
	_check(JSON.stringify(identity_result["root"]) == JSON.stringify(identity), "migration: v3 identity preserved (no forced fields)")

func _same(a: Variant, b: Variant) -> bool:
	return JSON.stringify(a) == JSON.stringify(b)
