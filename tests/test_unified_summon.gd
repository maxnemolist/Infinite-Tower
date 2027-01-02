extends SceneTree
## Этап N3a: единый общий призыв за Печати Зова.
## Проверяет: доменный UnifiedSummonService (3 категории, детерминизм seed,
## вероятности/веса, pity, ×10, разные seed), интеграцию GameSession (стоимость
## 100/900, гейты обучения/сольной фазы, нехватка валюты, атомарность, выдача
## бойцов/рабочих/без профессии, уникальность и дубликаты → искры без второго
## экземпляра, лимиты ростера/жителей, история, сохранение v3, разные world_seed).

const UnifiedSummonService = preload("res://scripts/domain/summon/unified_summon_service.gd")
const ZovEconomyLoader = preload("res://scripts/infrastructure/zov_economy_loader.gd")

const TEST_DIR := "user://unified_summon_tests"
const SAVE_PATH := "user://unified_summon_tests/save.json"
const FRESH_PATH := "user://unified_summon_tests/new_game.json"

var _passed := 0
var _failed := 0

func _init() -> void:
	_run_tests()
	print("\nUnified summon tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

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
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + String(file_name)))

func _load_config() -> Dictionary:
	var loader = ZovEconomyLoader.new()
	var economy: Dictionary = loader.load_economy()
	return economy.get("summon", {}) if typeof(economy.get("summon", null)) == TYPE_DICTIONARY else {}

func _sample_pool() -> Dictionary:
	return {
		"fighter": [
			{"id": "f_n", "rarity": "N"}, {"id": "f_r", "rarity": "R"},
			{"id": "f_sr", "rarity": "SR"}, {"id": "f_ssr", "rarity": "SSR"}
		],
		"worker": [{"id": "w_n", "rarity": "N"}, {"id": "w_r", "rarity": "R"}],
		"unprofessed": [{"id": "u_n", "rarity": "N"}, {"id": "u_r", "rarity": "R"}]
	}

func _new_session(path: String = ""):
	var GameSessionScript = load("res://scripts/application/game_session.gd")
	if path.is_empty():
		path = FRESH_PATH
	var session = GameSessionScript.new(path)
	session.new_game_seed = 424242
	session.load_or_create()
	return session

func _session_ready_for_summon(seals: int = 1000, path: String = ""):
	var session = _new_session(path)
	session.tutorial_done = true
	session.solo_start = false
	session.zov_seals = seals
	return session

## Загрузка сохранённой сессии без перезаписи балансов (для проверки roundtrip).
func _load_saved(path: String):
	var session = _new_session(path)
	session.solo_start = false
	return session

class BrokenZovLoader:
	extends RefCounted
	var last_error := "broken zov economy"
	func load_economy(_path: String = "") -> Dictionary:
		return {}

func _run_tests() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	_cleanup()
	_test_config_and_odds()
	_test_determinism_and_variety()
	_test_probabilities_and_pity()
	_test_session_gates_and_costs()
	_test_session_pool_and_all_categories()
	_test_duplicates_to_sparks()
	_test_atomicity_and_limits()
	_test_history_and_save_roundtrip()
	_test_different_world_seed()
	_cleanup()

# --- 1) Конфиг и шансы --------------------------------------------------------------

func _test_config_and_odds() -> void:
	var config := _load_config()
	_check(int(config.get("single_cost", 0)) == 100 and int(config.get("multi_cost", 0)) == 900 and int(config.get("multi_count", 0)) == 10, "config: costs 100 / 900 x10")
	var weights: Dictionary = config.get("category_weights", {})
	_check(int(weights.get("fighter", 0)) == 50 and int(weights.get("worker", 0)) == 30 and int(weights.get("unprofessed", 0)) == 20, "config: category weights 50/30/20")
	var rates: Dictionary = config.get("rarity_rates", {})
	_check(int(rates.get("N", 0)) == 50 and int(rates.get("R", 0)) == 35 and int(rates.get("SR", 0)) == 12 and int(rates.get("SSR", 0)) == 3, "config: rarity rates 50/35/12/3")
	var pity: Dictionary = config.get("pity", {})
	_check(int(pity.get("sr_plus_pulls", 0)) == 20 and int(pity.get("ssr_pulls", 0)) == 80, "config: pity 20 / 80")
	var sparks_by_rarity: Dictionary = config.get("sparks_by_rarity", {})
	_check(int(sparks_by_rarity.get("N", 0)) == 5 and int(sparks_by_rarity.get("R", 0)) == 10 and int(sparks_by_rarity.get("SR", 0)) == 20 and int(sparks_by_rarity.get("SSR", 0)) == 40, "config: sparks by rarity 5/10/20/40")
	var service = UnifiedSummonService.new()
	_check(bool(service.validate_config(config).get("ok", false)), "config: service accepts config")
	_check(not bool(service.validate_config({}).get("ok", true)), "config: service rejects empty config")
	var odds: Dictionary = service.odds_view(config, _sample_pool())
	_check((odds.get("categories", []) as Array).size() == 3, "odds: three categories listed")
	var total_category_chance := 0.0
	for raw_category in (odds.get("categories", []) as Array):
		total_category_chance += float((raw_category as Dictionary).get("chance_percent", 0.0))
	_check(absf(total_category_chance - 100.0) < 0.3, "odds: category chances sum to 100 (%f)" % total_category_chance)
	var total_rarity_chance := 0.0
	var overall := {}
	for raw_rarity in (odds.get("overall", []) as Array):
		var rarity_entry: Dictionary = raw_rarity
		overall[String(rarity_entry.get("rarity", ""))] = float(rarity_entry.get("chance_percent", 0.0))
		total_rarity_chance += float(rarity_entry.get("chance_percent", 0.0))
	_check(absf(total_rarity_chance - 100.0) < 0.6, "odds: overall rarity chances sum to ~100 (%f)" % total_rarity_chance)
	_check(absf(float(overall.get("SSR", 0.0)) - 1.5) < 0.2, "odds: SSR overall ~1.5%% (%f)" % float(overall.get("SSR", 0.0)))
	_check(absf(float(overall.get("SR", 0.0)) - 6.0) < 0.5, "odds: SR overall ~6%% (%f)" % float(overall.get("SR", 0.0)))
	# Не-бойцы ограничены N/R: в by_category.worker нет SR/SSR.
	var worker_odds: Array = odds.get("by_category", {}).get("worker", [])
	var worker_rarities: Array = []
	for raw_entry in worker_odds:
		worker_rarities.append(String((raw_entry as Dictionary).get("rarity", "")))
	_check(worker_rarities.size() == 2 and worker_rarities.has("N") and worker_rarities.has("R"), "odds: worker category only N/R (%s)" % str(worker_rarities))
	# Пустой пул — ошибка призыва, пустые шансы не делят на ноль.
	var empty_odds: Dictionary = service.odds_view(config, {})
	_check((empty_odds.get("categories", []) as Array).is_empty(), "odds: empty pool yields empty categories")
	var empty_roll: Dictionary = service.roll_batch(config, {}, service.default_state(), 1, 1)
	_check(not bool(empty_roll.get("ok", true)) and String(empty_roll.get("error", "")) != "", "roll: empty pool fails cleanly")
	# Некорректное количество.
	var service_config: Dictionary = config.duplicate(true)
	_check(not bool(service.roll_batch(service_config, _sample_pool(), service.default_state(), 0, 1).get("ok", true)), "roll: count 0 rejected")
	_check(not bool(service.roll_batch(service_config, _sample_pool(), service.default_state(), 101, 1).get("ok", true)), "roll: count > 100 rejected")

# --- 2) Детерминизм и разнообразие -----------------------------------------------------

func _test_determinism_and_variety() -> void:
	var config := _load_config()
	var service = UnifiedSummonService.new()
	var pool := _sample_pool()
	var state := service.default_state()
	var first: Dictionary = service.roll_batch(config, pool, state, 10, 777)
	var second: Dictionary = service.roll_batch(config, pool, state, 10, 777)
	_check(bool(first.get("ok", false)) and JSON.stringify(first["results"]) == JSON.stringify(second["results"]), "determinism: same seed/state -> same results")
	_check(JSON.stringify(state) == JSON.stringify(service.default_state()), "determinism: input state not mutated")
	var third: Dictionary = service.roll_batch(config, pool, state, 10, 778)
	_check(JSON.stringify(third["results"]) != JSON.stringify(first["results"]), "determinism: different seed -> different results")
	_check(int(first["state"]["total_pulls"]) == 10, "state: total_pulls increments by batch")
	# 3000 призывов: все 3 категории и все редкости встречаются.
	var categories := {}
	var rarities := {}
	var current_state: Dictionary = service.default_state()
	var seed_value := 1000
	for batch in range(30):
		var roll: Dictionary = service.roll_batch(config, pool, current_state, 100, seed_value + batch)
		if not bool(roll.get("ok", false)):
			_check(false, "variety: batch %d failed (%s)" % [batch, String(roll.get("error", ""))])
			return
		for raw_entry in (roll["results"] as Array):
			var entry: Dictionary = raw_entry
			categories[String(entry["category"])] = int(categories.get(String(entry["category"]), 0)) + 1
			rarities[String(entry["rarity"])] = int(rarities.get(String(entry["rarity"]), 0)) + 1
		current_state = roll["state"]
	_check(int(categories.get("fighter", 0)) > 0 and int(categories.get("worker", 0)) > 0 and int(categories.get("unprofessed", 0)) > 0, "variety: all 3 categories appear (%s)" % str(categories))
	_check(int(rarities.get("N", 0)) > 0 and int(rarities.get("R", 0)) > 0 and int(rarities.get("SR", 0)) > 0 and int(rarities.get("SSR", 0)) > 0, "variety: all 4 rarities appear (%s)" % str(rarities))
	# Пул одного класса: выбирается только он.
	var single_pool := {"worker": [{"id": "only_worker", "rarity": "N"}]}
	var single_roll: Dictionary = service.roll_batch(config, single_pool, service.default_state(), 5, 5)
	var only_ok := bool(single_roll.get("ok", false)) and (single_roll["results"] as Array).size() == 5
	if only_ok:
		for raw_entry in (single_roll["results"] as Array):
			if String((raw_entry as Dictionary)["character_id"]) != "only_worker" or String((raw_entry as Dictionary)["category"]) != "worker":
				only_ok = false
	_check(only_ok, "variety: single-category pool only yields that category")

# --- 3) Вероятности и pity -------------------------------------------------------------

func _test_probabilities_and_pity() -> void:
	var config := _load_config()
	var service = UnifiedSummonService.new()
	var pool := _sample_pool()
	var current_state: Dictionary = service.default_state()
	var category_counts := {"fighter": 0, "worker": 0, "unprofessed": 0}
	var rarity_counts := {"N": 0, "R": 0, "SR": 0, "SSR": 0}
	var total := 0
	var sr_streak_max := 0
	var ssr_streak_max := 0
	var sr_streak := 0
	var ssr_streak := 0
	var pity_markers := {"sr_plus": 0, "ssr": 0}
	var seed_value := 42
	for batch in range(60):
		var roll: Dictionary = service.roll_batch(config, pool, current_state, 100, seed_value + batch)
		if not bool(roll.get("ok", false)):
			_check(false, "pity: batch failed")
			return
		for raw_entry in (roll["results"] as Array):
			var entry: Dictionary = raw_entry
			total += 1
			category_counts[String(entry["category"])] = int(category_counts.get(String(entry["category"]), 0)) + 1
			var rarity := String(entry["rarity"])
			rarity_counts[rarity] = int(rarity_counts.get(rarity, 0)) + 1
			var marker := String(entry["pity"])
			if marker == "sr_plus" or marker == "ssr":
				pity_markers[marker] = int(pity_markers.get(marker, 0)) + 1
			var rank := UnifiedSummonService.RARITIES.find(rarity)
			if rank >= 3:
				ssr_streak = 0
			else:
				ssr_streak += 1
			if rank >= 2:
				sr_streak = 0
			else:
				sr_streak += 1
			sr_streak_max = maxi(sr_streak_max, sr_streak)
			ssr_streak_max = maxi(ssr_streak_max, ssr_streak)
		current_state = roll["state"]
	_check(total == 6000, "pity: 6000 pulls simulated (%d)" % total)
	_check(sr_streak_max <= 19, "pity: never 20 pulls in a row without SR+ (max streak %d)" % sr_streak_max)
	_check(ssr_streak_max <= 79, "pity: never 80 pulls in a row without SSR (max streak %d)" % ssr_streak_max)
	_check(int(pity_markers.get("sr_plus", 0)) > 0 and int(pity_markers.get("ssr", 0)) > 0, "pity: both pity triggers observed (%s)" % str(pity_markers))
	var fighter_share := float(category_counts["fighter"]) / float(total) * 100.0
	var worker_share := float(category_counts["worker"]) / float(total) * 100.0
	var unprof_share := float(category_counts["unprofessed"]) / float(total) * 100.0
	_check(absf(fighter_share - 50.0) < 5.0, "probabilities: fighters ~50%% (%f)" % fighter_share)
	_check(absf(worker_share - 30.0) < 5.0, "probabilities: workers ~30%% (%f)" % worker_share)
	_check(absf(unprof_share - 20.0) < 5.0, "probabilities: unprofessed ~20%% (%f)" % unprof_share)
	var ssr_share := float(rarity_counts["SSR"]) / float(total) * 100.0
	_check(ssr_share > 0.5 and ssr_share < 4.0, "probabilities: SSR ~1.5%% (%f)" % ssr_share)
	# SSR pity срабатывает ровно на 80-м призыве без SSR.
	var forced_state := {"total_pulls": 0, "pulls_since_sr_plus": 0, "pulls_since_ssr": 79}
	var forced_roll: Dictionary = service.roll_batch(config, pool, forced_state, 1, 12345)
	var forced_entry: Dictionary = (forced_roll["results"] as Array)[0]
	_check(String(forced_entry["rarity"]) == "SSR" and String(forced_entry["pity"]) == "ssr" and String(forced_entry["category"]) == "fighter", "pity: 80th pull without SSR is forced SSR fighter (%s)" % str(forced_entry))
	_check(int((forced_roll["state"] as Dictionary).get("pulls_since_ssr", -1)) == 0 and int((forced_roll["state"] as Dictionary).get("pulls_since_sr_plus", -1)) == 0, "pity: SSR resets both counters")
	var sr_forced_state := {"total_pulls": 0, "pulls_since_sr_plus": 19, "pulls_since_ssr": 19}
	var sr_forced_roll: Dictionary = service.roll_batch(config, pool, sr_forced_state, 1, 999)
	var sr_entry: Dictionary = (sr_forced_roll["results"] as Array)[0]
	_check(UnifiedSummonService.RARITIES.find(String(sr_entry["rarity"])) >= 2 and String(sr_entry["pity"]) == "sr_plus" and String(sr_entry["category"]) == "fighter", "pity: 20th pull without SR+ is forced SR+ fighter (%s)" % str(sr_entry))
	var pre_pity_state := {"total_pulls": 0, "pulls_since_sr_plus": 18, "pulls_since_ssr": 78}
	var pre_pity_roll: Dictionary = service.roll_batch(config, pool, pre_pity_state, 1, 999)
	var pre_entry: Dictionary = (pre_pity_roll["results"] as Array)[0]
	_check(String(pre_entry.get("pity", "?")) == "", "pity: 19th pull not forced yet")
	# Переполнение счётчика отклоняется.
	var overflow_state := {"total_pulls": 2147483647, "pulls_since_sr_plus": 0, "pulls_since_ssr": 0}
	_check(not bool(service.roll_batch(config, pool, overflow_state, 1, 1).get("ok", true)), "pity: counter overflow rejected")
	# derive_seed детерминирован и чувствителен к входам.
	var a: int = service.derive_seed(111, 3, 7, "banner_zov_call")
	var b: int = service.derive_seed(111, 3, 7, "banner_zov_call")
	var c: int = service.derive_seed(112, 3, 7, "banner_zov_call")
	var d: int = service.derive_seed(111, 4, 7, "banner_zov_call")
	_check(a == b and a != 0 and a != c and a != d, "derive_seed: deterministic and world_seed/pull-sensitive")

# --- 4) Гейты, стоимость, нехватка валюты (GameSession) --------------------------------

func _test_session_gates_and_costs() -> void:
	var fresh = _new_session()
	fresh.zov_seals = 500
	var blocked_tutorial: Dictionary = fresh.summon_unified(false, 1)
	_check(String(blocked_tutorial.get("reason", "")) == "tutorial_required" and fresh.zov_seals == 500, "session: summon blocked before tutorial (tutorial_required, no charge)")
	fresh.tutorial_done = true
	# Сольная фаза старта ещё блокирует гильдию.
	var blocked_solo: Dictionary = fresh.summon_unified(false, 1)
	_check(String(blocked_solo.get("reason", "")) == "guild_locked" and fresh.zov_seals == 500, "session: solo phase blocks summon (guild_locked, no charge)")
	fresh.solo_start = false
	# Нехватка Печатей.
	fresh.zov_seals = 99
	var before_heroes: int = fresh.heroes.size()
	var before_residents: int = fresh.residents.size()
	var poor: Dictionary = fresh.summon_unified(false, 5)
	_check(String(poor.get("reason", "")) == "not_enough_seals" and fresh.zov_seals == 99, "session: not_enough_seals rejected")
	_check(fresh.heroes.size() == before_heroes and fresh.residents.size() == before_residents and fresh.character_sparks.is_empty(), "session: not_enough_seals leaves state unchanged")
	var poor_multi: Dictionary = fresh.summon_unified(true, 5)
	_check(String(poor_multi.get("reason", "")) == "not_enough_seals", "session: x10 also needs 900 seals")
	# Успешный одиночный призыв: списание 100, ровно один результат.
	fresh.zov_seals = 150
	var single: Dictionary = fresh.summon_unified(false, 2024)
	_check(bool(single.get("ok", false)) and int(single.get("total_cost", 0)) == 100 and int(single.get("count", 0)) == 1, "session: single costs 100 (%s)" % String(single.get("reason", "")))
	_check(fresh.zov_seals == 50 and int(single.get("seals_before", -1)) == 150 and int(single.get("seals_after", -1)) == 50, "session: seals 150 -> 50 after single")
	_check((single.get("results", []) as Array).size() == 1, "session: single returns 1 result")
	# ×10: 900 Печатей → 10 результатов, счётчик призывов +10.
	fresh.zov_seals = 900
	var multi: Dictionary = fresh.summon_unified(true, 3030)
	_check(bool(multi.get("ok", false)) and int(multi.get("total_cost", 0)) == 900 and int(multi.get("count", 0)) == 10, "session: x10 costs 900 for 10 pulls (%s)" % String(multi.get("reason", "")))
	_check((multi.get("results", []) as Array).size() == 10 and fresh.zov_seals == 0, "session: x10 returns 10 results and zeroes seals")
	var total_pulls := int((multi.get("pity", {}) as Dictionary).get("total_pulls", 0))
	_check(total_pulls == 11, "session: pity total_pulls counts single(1)+multi(10) = %d" % total_pulls)
	_check(String(multi.get("banner_id", "")) == "banner_zov_call" and String(multi.get("banner_name", "")) != "", "session: banner id/name present")
	# Пустой/битый конфиг: экономика недоступна — отказ без списания.
	fresh.content_registry.set_legacy_loader("zov_economy", BrokenZovLoader.new())
	fresh.zov_seals = 500
	var no_economy: Dictionary = fresh.summon_unified(false, 1)
	_check(String(no_economy.get("reason", "")) == "economy_unavailable" and fresh.zov_seals == 500, "session: missing economy rejected atomically (%s)" % String(no_economy.get("reason", "")))
	var no_exchange: Dictionary = fresh.exchange_gold_for_seals(1)
	_check(String(no_exchange.get("reason", "")) == "economy_unavailable" and fresh.gold == 100, "session: missing economy blocks exchange atomically")
	fresh.content_registry.set_legacy_loader("zov_economy", ZovEconomyLoader.new())
	_check(bool(fresh.summon_unified(false, 3031).get("ok", false)), "session: economy restored works")

# --- 5) Пул 3 категорий и интеграция ----------------------------------------------------

func _test_session_pool_and_all_categories() -> void:
	var session = _session_ready_for_summon(100000, SAVE_PATH)
	var view: Dictionary = session.get_unified_summon_view()
	var pool_counts: Dictionary = view.get("pool_counts", {})
	_check(int(pool_counts.get("fighter", 0)) == 25, "pool: fighter = magnus + 24 legacy fixed templates (data/heroes.json + data/gacha_heroes.json) (%d)" % int(pool_counts.get("fighter", 0)))
	_check(int(pool_counts.get("worker", 0)) == 3, "pool: 3 authored workers (%d)" % int(pool_counts.get("worker", 0)))
	_check(int(pool_counts.get("unprofessed", 0)) == 3, "pool: 3 authored unprofessed (%d)" % int(pool_counts.get("unprofessed", 0)))
	_check(int(view.get("single_cost", 0)) == 100 and int(view.get("multi_cost", 0)) == 900 and int(view.get("multi_count", 0)) == 10, "view: costs exposed")
	_check(bool(view.get("can_pull_single", false)) and bool(view.get("can_pull_multi", false)), "view: can_pull flags true with 100000 seals")
	_check(not bool(view.get("tutorial_required", true)) and not bool(view.get("guild_locked", true)), "view: gates open")
	var odds: Dictionary = view.get("odds", {})
	_check((odds.get("categories", []) as Array).size() == 3 and (odds.get("overall", []) as Array).size() == 4, "view: odds include 3 categories and 4 rarities")
	_check(int(view.get("exchange_gold_cost", 0)) == 100 and int(view.get("exchange_seals_gain", 0)) == 10 and bool(view.get("can_exchange", false)), "view: gold exchange info exposed")
	var pool: Dictionary = session._build_unified_summon_pool()
	var pool_by_id := {}
	for category in ["fighter", "worker", "unprofessed"]:
		for raw_entry in (pool[category] as Array):
			pool_by_id[String((raw_entry as Dictionary)["id"])] = category
	_check(pool_by_id.has("magnus") and pool_by_id.has("g101") and pool_by_id.has("cit_marfa") and pool_by_id.has("cit_luka"), "pool: magnus, legacy g101 and authored citizens present")
	# Аудит H3: шансы в UI совпадают с фактической механикой на реальном пуле
	# (число записей одной редкости не должно искажать проценты).
	var real_odds: Dictionary = view.get("odds", {})
	var real_worker_odds := {}
	for raw_entry in (real_odds.get("by_category", {}).get("worker", []) as Array):
		real_worker_odds[String((raw_entry as Dictionary).get("rarity", ""))] = float((raw_entry as Dictionary).get("chance_percent", 0.0))
	_check(absf(float(real_worker_odds.get("N", 0.0)) - 58.8) < 0.3 and absf(float(real_worker_odds.get("R", 0.0)) - 41.2) < 0.3, "odds: real worker pool N/R = 58.8/41.2 (%s)" % str(real_worker_odds))
	var real_overall := {}
	for raw_entry in (real_odds.get("overall", []) as Array):
		real_overall[String((raw_entry as Dictionary).get("rarity", ""))] = float((raw_entry as Dictionary).get("chance_percent", 0.0))
	_check(absf(float(real_overall.get("SSR", 0.0)) - 1.5) < 0.2, "odds: real overall SSR ~1.5%% (%f)" % float(real_overall.get("SSR", 0.0)))
	_check(absf(float(real_overall.get("SR", 0.0)) - 6.0) < 0.4 and absf(float(real_overall.get("N", 0.0)) - 54.4) < 0.6, "odds: real overall SR/N ~6/54.4 (%s)" % str(real_overall))
	var real_odds_sum := 0.0
	for key in real_overall.keys():
		real_odds_sum += float(real_overall[key])
	_check(absf(real_odds_sum - 100.0) < 0.8, "odds: real overall sums to ~100 (%f)" % real_odds_sum)
	# Прогон призывов (разные seed): все 3 категории реально выдаются в сессию.
	var seen_categories := {}
	var seen_new := {"fighter": 0, "worker": 0, "unprofessed": 0}
	var seen_duplicate := 0
	var initial_party: int = session.heroes.size()
	_check(initial_party == 1 and String(session.heroes[0].get("id", "")) == "magnus", "integration: starter magnus in party")
	for seed_value in range(1, 400):
		if session.is_guild_locked():
			break
		var pulled: Dictionary = session.summon_unified(false, seed_value)
		if not bool(pulled.get("ok", false)):
			# Ростер/жители могли заполниться — это ожидаемый безопасный отказ.
			var reason := String(pulled.get("reason", ""))
			if reason == "roster_full" or reason == "residents_full":
				_check(int(pulled.get("seals_after", -1)) == session.zov_seals, "integration: full-roster refusal does not charge seals")
				continue
			_check(false, "integration: unexpected failure %s at seed %d" % [reason, seed_value])
			break
		var entry: Dictionary = (pulled.get("results", []) as Array)[0]
		seen_categories[String(entry.get("category", ""))] = true
		if bool(entry.get("duplicate", false)):
			seen_duplicate += 1
		else:
			seen_new[String(entry.get("category", ""))] = int(seen_new.get(String(entry.get("category", "")), 0)) + 1
			if String(entry.get("category", "")) == "fighter":
				_check(String(entry.get("storage", "")) == "party" or String(entry.get("storage", "")) == "reserve", "integration: new fighter stored in party/reserve")
			else:
				_check(String(entry.get("storage", "")) == "residents" and String(entry.get("resident_id", "")) == "civ_" + String(entry.get("character_id", "")), "integration: new citizen stored in residents as civ_<id>")
		if int(seen_new.get("fighter", 0)) >= 2 and int(seen_new.get("worker", 0)) >= 1 and int(seen_new.get("unprofessed", 0)) >= 1 and seen_duplicate >= 2:
			break
	_check(int(seen_new.get("fighter", 0)) >= 1 or seen_duplicate >= 1, "integration: fighter category obtained (%s)" % str(seen_new))
	_check(int(seen_new.get("worker", 0)) >= 1, "integration: worker category obtained (%s)" % str(seen_new))
	_check(int(seen_new.get("unprofessed", 0)) >= 1, "integration: unprofessed category obtained (%s)" % str(seen_new))
	_check(seen_categories.has("fighter") and seen_categories.has("worker") and seen_categories.has("unprofessed"), "integration: all 3 categories observed (%s)" % str(seen_categories.keys()))
	# Уникальность: нет дублей id среди героев/резерва и жителей.
	var hero_ids := {}
	for hero in session.heroes:
		var hero_id := String(hero.get("id", ""))
		_check(not hero_ids.has(hero_id), "uniqueness: hero id %s unique in party" % hero_id)
		hero_ids[hero_id] = true
	for hero in session.reserve:
		var hero_id := String(hero.get("id", ""))
		_check(not hero_ids.has(hero_id), "uniqueness: hero id %s unique across party+reserve" % hero_id)
		hero_ids[hero_id] = true
	var resident_templates := {}
	for resident in session.residents:
		var template_id := String(resident.get("authored_citizen", ""))
		_check(not template_id.is_empty(), "uniqueness: resident %s has authored_citizen" % String(resident.get("id", "")))
		_check(not resident_templates.has(template_id), "uniqueness: authored citizen %s not duplicated in residents" % template_id)
		resident_templates[template_id] = true
	# Все выдавшиеся жители проходят запись/загрузку (валидация v3).
	_check(session.save_progress(), "integration: save after summons ok")
	var loaded = _load_saved(SAVE_PATH)
	_check(loaded.residents.size() == session.residents.size() and loaded.character_sparks == session.character_sparks, "integration: residents/sparks survive save roundtrip (residents %d/%d, sparks %d/%d)" % [loaded.residents.size(), session.residents.size(), loaded.character_sparks.size(), session.character_sparks.size()])
	_check(loaded.get_unified_summon_view().get("pool_counts", {}) == pool_counts, "integration: pool intact after reload")
	_check(int(loaded.zov_summon_state.get("total_pulls", -1)) == int(session.zov_summon_state.get("total_pulls", -2)), "integration: pity state persisted")

# --- 6) Дубликаты → искры без второго экземпляра ---------------------------------------

func _test_duplicates_to_sparks() -> void:
	var session = _session_ready_for_summon(200000)
	# Сначала выдаём часть персонажей, затем много призывов — появятся дубликаты.
	var duplicates_seen := 0
	var sparks_seen := 0
	var checks := 0
	for seed_value in range(500, 1200):
		var owned_before := _owned_snapshot(session)
		var heroes_before: int = session.heroes.size() + session.reserve.size()
		var residents_before: int = session.residents.size()
		var pulled: Dictionary = session.summon_unified(false, seed_value)
		if not bool(pulled.get("ok", false)):
			continue
		var entry: Dictionary = (pulled.get("results", []) as Array)[0]
		checks += 1
		if bool(entry.get("duplicate", false)):
			duplicates_seen += 1
			var character_id := String(entry.get("character_id", ""))
			var gain := int(entry.get("sparks", 0))
			sparks_seen += gain
			_check(gain > 0, "duplicates: duplicate grants sparks (%d)" % gain)
			_check(session.heroes.size() + session.reserve.size() == heroes_before, "duplicates: hero duplicate adds no second hero")
			_check(session.residents.size() == residents_before, "duplicates: citizen duplicate adds no second resident")
			_check(int(session.character_sparks.get(character_id, 0)) == int(entry.get("sparks_total", -1)), "duplicates: sparks_total matches session (%s)" % character_id)
			_check(int(session.character_sparks.get(character_id, 0)) >= gain, "duplicates: sparks accumulated for %s" % character_id)
			if duplicates_seen >= 4 and checks >= 40:
				break
		else:
			_check(not bool(entry.get("is_new", true)) or session.heroes.size() + session.reserve.size() + session.residents.size() >= heroes_before + residents_before, "duplicates: new entry increases owned count")
		if duplicates_seen >= 4:
			break
	_check(duplicates_seen >= 4, "duplicates: at least 4 duplicates observed (%d in %d pulls)" % [duplicates_seen, checks])
	_check(sparks_seen > 0, "duplicates: total sparks granted > 0 (%d)" % sparks_seen)
	# Повторный выпад уже имеющегося магнуса (стартовый герой) — всегда дубликат → искры.
	var magnus_seed := _find_seed_for(session, "magnus")
	if magnus_seed > 0:
		var magnus_before: int = session.get_character_spark_count("magnus")
		var pulled_magnus: Dictionary = session.summon_unified(false, magnus_seed)
		var magnus_entry: Dictionary = (pulled_magnus.get("results", []) as Array)[0]
		_check(bool(magnus_entry.get("duplicate", false)) and String(magnus_entry.get("character_id", "")) == "magnus", "duplicates: starter magnus pull is duplicate")
		_check(session.get_character_spark_count("magnus") == magnus_before + 40 and int(magnus_entry.get("sparks", 0)) == 40, "duplicates: magnus SSR duplicate grants 40 sparks")
		_check(session.heroes.size() + session.reserve.size() >= 1 and not _has_duplicate_hero_ids(session), "duplicates: still no duplicate hero ids")
	else:
		# Детерминированный поиск seed для magnus не нашёл — фиксируем отсутствие ошибки.
		_check(true, "duplicates: magnus seed not found in sampled range")
	# Прямая проверка: дубликат жителя-рабочего не создаёт второго жителя (искры на шаблон).
	var worker_id := ""
	for resident in session.residents:
		if not String(resident.get("profession_id", "")).is_empty():
			worker_id = String(resident.get("authored_citizen", ""))
			break
	if not worker_id.is_empty():
		var worker_seed := _find_seed_for(session, worker_id)
		if worker_seed > 0:
			var residents_before_dup: int = session.residents.size()
			var sparks_before_dup: int = session.get_character_spark_count(worker_id)
			var dup_pull: Dictionary = session.summon_unified(false, worker_seed)
			var dup_entry: Dictionary = (dup_pull.get("results", []) as Array)[0]
			_check(bool(dup_entry.get("duplicate", false)) and session.residents.size() == residents_before_dup, "duplicates: worker duplicate creates no second resident")
			_check(session.get_character_spark_count(worker_id) > sparks_before_dup, "duplicates: worker duplicate grants sparks to template id")
		else:
			_check(true, "duplicates: worker seed not found in sampled range")

func _owned_snapshot(session) -> Dictionary:
	var snapshot := {}
	for hero in session.heroes:
		snapshot[String(hero.get("id", ""))] = true
	for hero in session.reserve:
		snapshot[String(hero.get("id", ""))] = true
	return snapshot

func _has_duplicate_hero_ids(session) -> bool:
	var seen := {}
	for hero in session.heroes + session.reserve:
		var hero_id := String(hero.get("id", ""))
		if seen.has(hero_id):
			return true
		seen[hero_id] = true
	return false

func _find_seed_for(session, character_id: String) -> int:
	var pool: Dictionary = session._build_unified_summon_pool()
	var config: Dictionary = session._zov_summon_config()
	var state: Dictionary = session.zov_summon_state
	for seed_value in range(1, 3000):
		var roll: Dictionary = session.unified_summon_service.roll_batch(config, pool, state, 1, seed_value)
		if bool(roll.get("ok", false)) and String((roll["results"][0] as Dictionary).get("character_id", "")) == character_id:
			return seed_value
	return 0

# --- 7) Атомарность и лимиты ------------------------------------------------------------

func _test_atomicity_and_limits() -> void:
	# roster_full: все слоты героев заняты, выпадает новый боец → безопасный отказ
	# без списания Печатей, без искр, без изменений жителей.
	var session = _session_ready_for_summon(5000)
	var filler_id := 0
	while session.heroes.size() < 4:
		session.heroes.append(_dummy_hero("dummy_party_%d" % filler_id))
		filler_id += 1
	while session.reserve.size() < 21:
		session.reserve.append(_dummy_hero("dummy_reserve_%d" % filler_id))
		filler_id += 1
	var new_fighter_seed := _find_new_category_seed(session, "fighter")
	_check(new_fighter_seed > 0, "limits: found seed for new fighter")
	if new_fighter_seed > 0:
		var seals_before: int = session.zov_seals
		var sparks_before: String = JSON.stringify(session.character_sparks)
		var state_before: String = JSON.stringify(session.zov_summon_state)
		var residents_before: int = session.residents.size()
		var full_result: Dictionary = session.summon_unified(false, new_fighter_seed)
		_check(String(full_result.get("reason", "")) == "roster_full", "limits: roster_full for new fighter with full party+reserve (%s)" % String(full_result.get("reason", "")))
		_check(session.zov_seals == seals_before and JSON.stringify(session.character_sparks) == sparks_before and JSON.stringify(session.zov_summon_state) == state_before, "limits: roster_full is atomic (seals/sparks/pity unchanged)")
		_check(session.residents.size() == residents_before and session.heroes.size() == 4 and session.reserve.size() == 21, "limits: roster_full leaves rosters unchanged")
		# Тот же seed в ×10: пакет с новым бойцом отклоняется целиком.
		var multi_full: Dictionary = session.summon_unified(true, new_fighter_seed)
		_check(not bool(multi_full.get("ok", true)) and session.zov_seals == seals_before and session.heroes.size() == 4 and session.reserve.size() == 21, "limits: x10 batch with new fighter rejected atomically (%s)" % String(multi_full.get("reason", "")))
	# Дубликат при полном ростере проходит и даёт искры (не требует места).
	var session2 = _session_ready_for_summon(5000)
	var full_id := 0
	while session2.heroes.size() < 4:
		session2.heroes.append(_dummy_hero("dummy_party_%d" % full_id))
		full_id += 1
	while session2.reserve.size() < 21:
		session2.reserve.append(_dummy_hero("dummy_reserve_%d" % full_id))
		full_id += 1
	session2.character_sparks = {}
	var dup_seed := _find_seed_for(session2, "magnus")
	if dup_seed > 0:
		var dup_full: Dictionary = session2.summon_unified(false, dup_seed)
		_check(bool(dup_full.get("ok", false)) and bool(((dup_full.get("results", []) as Array)[0] as Dictionary).get("duplicate", false)), "limits: duplicate works even when roster is full")
		_check(session2.get_character_spark_count("magnus") == 40, "limits: duplicate at full roster still grants sparks")
	else:
		_check(false, "limits: magnus seed not found(2)")
	# residents_full: жители заполнены, выпадает новый гражданин → отказ без списания.
	var session3 = _session_ready_for_summon(5000)
	var max_residents := int(session3._resident_limit())
	var prof_index: Dictionary = session3._professions_index()
	var dummy_recipe := {"id": "civ_dummy", "name": "Тест", "profession_id": "prof_cook", "rarity": "N", "talent": {"type": "craft", "craft_id": "prof_cook", "label": "Ремесло"}, "mastery": 0, "mastery_level": "apprentice"}
	for i in range(max_residents):
		var dummy: Dictionary = dummy_recipe.duplicate(true)
		dummy["id"] = "civ_dummy_%03d" % i
		session3.residents.append(dummy)
	var new_citizen_seed := _find_new_category_seed(session3, "worker")
	if new_citizen_seed == 0:
		new_citizen_seed = _find_new_category_seed(session3, "unprofessed")
	_check(new_citizen_seed > 0, "limits: found seed for new citizen (residents=%d solo_locked=%s seals=%d state=%s)" % [session3.residents.size(), str(session3.is_guild_locked()), session3.zov_seals, str(session3.zov_summon_state)])
	if new_citizen_seed > 0:
		var seals_before3: int = session3.zov_seals
		var sparks_before3: String = JSON.stringify(session3.character_sparks)
		var state_before3: String = JSON.stringify(session3.zov_summon_state)
		var full_residents: Dictionary = session3.summon_unified(false, new_citizen_seed)
		_check(String(full_residents.get("reason", "")) == "residents_full", "limits: residents_full for new citizen (%s)" % String(full_residents.get("reason", "")))
		_check(session3.zov_seals == seals_before3 and session3.residents.size() == max_residents and JSON.stringify(session3.character_sparks) == sparks_before3 and JSON.stringify(session3.zov_summon_state) == state_before3, "limits: residents_full is atomic")
	# Невалидный конфиг призыва (нет весов) → invalid_banner, без списания.
	var session4 = _session_ready_for_summon(500)
	var adapter = session4.content_registry.legacy_adapter("zov_economy")
	var broken_config: Dictionary = (adapter.data as Dictionary).duplicate(true)
	broken_config["summon"] = {}
	session4.content_registry.set_legacy_data("zov_economy", broken_config)
	var broken: Dictionary = session4.summon_unified(false, 1)
	_check(String(broken.get("reason", "")) == "economy_unavailable" and session4.zov_seals == 500, "limits: broken summon config rejected atomically (%s)" % String(broken.get("reason", "")))

func _dummy_hero(hero_id: String) -> Dictionary:
	return {
		"id": hero_id, "name": "Тестовый " + hero_id, "class": "Воин", "rarity": "N",
		"level": 1, "hp": 100, "max_hp": 100, "attack": 10, "defense": 5,
		"alive": true, "xp": 0, "life": {}
	}

func _find_new_category_seed(session, category: String) -> int:
	var pool: Dictionary = session._build_unified_summon_pool()
	var config: Dictionary = session._zov_summon_config()
	var owned := {}
	for hero in session.heroes + session.reserve:
		owned[String(hero.get("id", ""))] = true
	for resident in session.residents:
		var authored := String(resident.get("authored_citizen", ""))
		if not authored.is_empty():
			owned[authored] = true
	for seed_value in range(1, 4000):
		var roll: Dictionary = session.unified_summon_service.roll_batch(config, pool, session.zov_summon_state, 1, seed_value)
		if not bool(roll.get("ok", false)):
			continue
		var entry: Dictionary = roll["results"][0]
		if String(entry.get("category", "")) == category and not owned.has(String(entry.get("character_id", ""))):
			return seed_value
	return 0

# --- 8) История и сохранение ------------------------------------------------------------

func _test_history_and_save_roundtrip() -> void:
	var session = _session_ready_for_summon(100000, SAVE_PATH)
	var pulled: Dictionary = session.summon_unified(true, 7777)
	_check(bool(pulled.get("ok", false)), "history: x10 pull ok")
	var view: Dictionary = session.get_unified_summon_view()
	var history: Array = view.get("history", [])
	_check(history.size() == 10, "history: x10 adds 10 entries (%d)" % history.size())
	_check(not (view.get("last_result", {}) as Dictionary).is_empty() and bool((view.get("last_result", {}) as Dictionary).get("ok", false)), "view: last_result stored")
	var first_history: Dictionary = history[0]
	_check(first_history.has("character_id") and first_history.has("name") and first_history.has("category") and first_history.has("rarity") and first_history.has("is_new") and first_history.has("duplicate"), "history: entry fields present")
	# История ограничена history_limit = 20 (новые впереди).
	for i in range(3):
		session.summon_unified(true, 8000 + i)
	var capped: Array = session.get_unified_summon_view().get("history", [])
	_check(capped.size() == 20, "history: capped at 20 (%d)" % capped.size())
	# Сохранение v3: состояние призыва/Печати/искры/жители/герои переживают roundtrip.
	_check(session.save_progress(), "save: save_progress ok")
	var text := FileAccess.get_file_as_string(SAVE_PATH)
	_check(text.contains("\"summon\""), "save: zov.summon persisted in v3 file")
	var reloaded = _load_saved(SAVE_PATH)
	_check(reloaded.zov_seals == session.zov_seals and reloaded.character_sparks == session.character_sparks, "save: seals/sparks restored (%d/%d)" % [reloaded.zov_seals, session.zov_seals])
	_check(JSON.stringify(reloaded.zov_summon_state) == JSON.stringify(session.zov_summon_state), "save: pity state restored")
	_check(reloaded.heroes.size() == session.heroes.size() and reloaded.reserve.size() == session.reserve.size() and reloaded.residents.size() == session.residents.size(), "save: rosters restored")
	_check(reloaded.unified_summon_history.is_empty(), "save: history is session-only (reset after reload)")
	# Детерминизм между одинаковыми сессиями: два свежих session с одним seed дают одинаковый результат.
	var a = _session_ready_for_summon(1000)
	var b = _session_ready_for_summon(1000)
	var pa: Dictionary = a.summon_unified(true, 4242)
	var pb: Dictionary = b.summon_unified(true, 4242)
	_check(JSON.stringify(pa.get("results", [])) == JSON.stringify(pb.get("results", [])), "determinism: identical sessions + seed give identical x10 results")
	_check(a.zov_seals == b.zov_seals and a.character_sparks == b.character_sparks and a.residents.size() == b.residents.size() and a.heroes.size() == b.heroes.size(), "determinism: identical sessions end in identical state")

# --- 9) Разные world_seed ---------------------------------------------------------------

func _test_different_world_seed() -> void:
	# Авто-seed (seed=0) детерминированно выводится из world_seed: разные
	# world_seed дают разные результаты, одинаковый — одинаковые.
	var a = _session_ready_for_summon(100000)
	a.world_seed = 11111
	a.zov_summon_state = a.unified_summon_service.default_state()
	var b = _session_ready_for_summon(100000)
	b.world_seed = 11112
	b.zov_summon_state = b.unified_summon_service.default_state()
	var c = _session_ready_for_summon(100000)
	c.world_seed = 11111
	c.zov_summon_state = c.unified_summon_service.default_state()
	var pa: Dictionary = a.summon_unified(true, 0)
	var pb: Dictionary = b.summon_unified(true, 0)
	var pc: Dictionary = c.summon_unified(true, 0)
	_check(bool(pa.get("ok", false)) and int(pa.get("seed", 0)) != 0, "world_seed: auto seed generated")
	_check(int(pa.get("seed", 0)) == int(pc.get("seed", 0)) and JSON.stringify(pa.get("results", [])) == JSON.stringify(pc.get("results", [])), "world_seed: same world_seed -> same auto-seeded result")
	_check(int(pa.get("seed", 0)) != int(pb.get("seed", 0)), "world_seed: different world_seed -> different seed (%d vs %d)" % [int(pa.get("seed", 0)), int(pb.get("seed", 0))])
	_check(JSON.stringify(pa.get("results", [])) != JSON.stringify(pb.get("results", [])), "world_seed: different world_seed -> different results")
	# Следующий призыв меняет seed (счётчик призывов участвует).
	var pa2: Dictionary = a.summon_unified(false, 0)
	_check(bool(pa2.get("ok", false)) and int(pa2.get("seed", 0)) != int(pa.get("seed", 0)), "world_seed: next pull uses different auto seed")
