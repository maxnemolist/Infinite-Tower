extends SceneTree

const GachaContentLoader = preload("res://scripts/infrastructure/gacha_content_loader.gd")
const GachaService = preload("res://scripts/domain/gacha/gacha_service.gd")

var _passed := 0
var _failed := 0
var _service = GachaService.new()

func _init() -> void:
	_run_tests()
	print("\nGachaService tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _run_tests() -> void:
	_test_state_helpers()
	_test_real_banner_determinism_and_purity()
	_test_roll_validation()
	_test_rarity_distribution()
	_test_sr_pity_guarantee()
	_test_ssr_pity_guarantee()
	_test_pity_gaps_over_sequence()
	_test_independent_banner_counters()
	_test_state_preservation_and_overflow()

func _real_banner() -> Dictionary:
	var loader = GachaContentLoader.new()
	var content: Dictionary = loader.load_content()
	if content.is_empty():
		return {}
	var banners: Array = content.get("banners", [])
	if banners.is_empty():
		return {}
	return banners[0]

func _make_banner(overrides: Dictionary = {}) -> Dictionary:
	var banner := {
		"id": "test_banner",
		"name": "Тестовый баннер",
		"description": "",
		"cost_gold": 10,
		"multi_pull_count": 3,
		"multi_pull_cost_gold": 25,
		"rarity_rates": {"N": 100},
		"pity": {"sr_plus_pulls": 0, "ssr_pulls": 0},
		"duplicate_gold": {"N": 0},
		"pool": [{"hero_id": "gN", "rarity": "N"}]
	}
	for key in overrides.keys():
		banner[key] = overrides[key]
	return banner

func _pool_rarity_map(banner: Dictionary) -> Dictionary:
	var result := {}
	for entry in (banner.get("pool", []) as Array):
		result[String((entry as Dictionary).get("hero_id", ""))] = String((entry as Dictionary).get("rarity", ""))
	return result

func _test_state_helpers() -> void:
	var initial: Dictionary = _service.default_state()
	_check(int(initial.get("total_pulls", -1)) == 0 and (initial.get("banners", null) as Dictionary).is_empty() and (initial.get("duplicates", null) as Dictionary).is_empty(), "state: default state shape")
	_check(_service.normalize_state(null) == initial, "state: null normalizes to default")
	_check(_service.normalize_state([]) == initial, "state: non-dict normalizes to default")
	var raw := {
		"total_pulls": 4.0,
		"banners": {
			"b1": {"pulls_since_sr_plus": 3.0, "pulls_since_ssr": 2, "extra": 9},
			"b2": "broken",
			" ": {"pulls_since_sr_plus": 1},
			"b3": {"pulls_since_sr_plus": -1, "pulls_since_ssr": "x"}
		},
		"duplicates": {"h001": 2.0, "bad": -1, "": 1}
	}
	var normalized: Dictionary = _service.normalize_state(raw)
	_check(int(normalized.get("total_pulls", -1)) == 4, "state: float total normalized to int")
	var banners: Dictionary = normalized.get("banners", {})
	_check(banners.size() == 2 and banners.has("b1") and banners.has("b3"), "state: invalid banners dropped")
	_check(int((banners["b1"] as Dictionary).get("pulls_since_sr_plus", -1)) == 3 and int((banners["b1"] as Dictionary).get("pulls_since_ssr", -1)) == 2, "state: banner counters normalized")
	_check(not (banners["b1"] as Dictionary).has("extra"), "state: unknown banner fields dropped")
	_check(int((banners["b3"] as Dictionary).get("pulls_since_sr_plus", -1)) == 0 and int((banners["b3"] as Dictionary).get("pulls_since_ssr", -1)) == 0, "state: invalid counters default to 0")
	var duplicates: Dictionary = normalized.get("duplicates", {})
	_check(duplicates.size() == 1 and int(duplicates.get("h001", -1)) == 2, "state: duplicates normalized")
	_check(_service.banner_pity("unknown", normalized) == {"pulls_since_sr_plus": 0, "pulls_since_ssr": 0}, "state: unknown banner pity defaults")
	_check(_service.banner_pity("b1", normalized) == {"pulls_since_sr_plus": 3, "pulls_since_ssr": 2}, "state: known banner pity returned")
	_check(int((raw["total_pulls"] as float)) == 4 and int(((raw["banners"] as Dictionary)["b1"] as Dictionary)["pulls_since_sr_plus"]) == 3, "state: normalize does not mutate input")

func _test_real_banner_determinism_and_purity() -> void:
	var banner := _real_banner()
	_check(not banner.is_empty(), "real banner: loaded")
	if banner.is_empty():
		return
	var state_before: Dictionary = _service.default_state()
	var snapshot := JSON.stringify(state_before)
	var first: Dictionary = _service.roll_batch(banner, state_before, 5, 424242)
	var second: Dictionary = _service.roll_batch(banner, state_before, 5, 424242)
	_check(bool(first.get("ok", false)) and bool(second.get("ok", false)), "determinism: both rolls ok")
	_check(JSON.stringify(first.get("results", [])) == JSON.stringify(second.get("results", [])), "determinism: same seed gives same results")
	_check(JSON.stringify(first.get("state", {})) == JSON.stringify(second.get("state", {})), "determinism: same seed gives same state")
	_check(JSON.stringify(state_before) == snapshot, "purity: input state not mutated")
	_check(int(first.get("count", 0)) == 5 and int(first.get("seed", 0)) == 424242, "roll: count and seed echoed")
	var results: Array = first.get("results", [])
	_check(results.size() == 5, "roll: five results")
	var pool_rarities := _pool_rarity_map(banner)
	for index in range(results.size()):
		var entry: Dictionary = results[index]
		_check(int(entry.get("slot", -1)) == index, "roll: slot %d numbered" % index)
		var hero_id := String(entry.get("hero_id", ""))
		var rarity := String(entry.get("rarity", ""))
		_check(pool_rarities.has(hero_id), "roll: hero %s from pool" % hero_id)
		_check(String(pool_rarities.get(hero_id, "")) == rarity, "roll: hero rarity matches pool")
		_check(String(entry.get("pity", "")) in ["", "sr_plus", "ssr"], "roll: pity marker valid")
	var state_after: Dictionary = first.get("state", {})
	_check(int(state_after.get("total_pulls", 0)) == 5, "roll: total_pulls incremented")
	var banner_counters: Dictionary = (state_after.get("banners", {}) as Dictionary).get("banner_tower_call", {})
	_check(typeof(banner_counters) == TYPE_DICTIONARY and (banner_counters as Dictionary).has("pulls_since_sr_plus") and (banner_counters as Dictionary).has("pulls_since_ssr"), "roll: banner counters stored")
	_check(typeof((banner_counters as Dictionary).get("pulls_since_sr_plus", null)) == TYPE_INT and typeof((banner_counters as Dictionary).get("pulls_since_ssr", null)) == TYPE_INT, "roll: counters are ints")
	var third: Dictionary = _service.roll_batch(banner, state_before, 5, 424243)
	_check(bool(third.get("ok", false)) and JSON.stringify(third.get("results", [])) != JSON.stringify(first.get("results", [])), "determinism: different seed gives different results")
	var single: Dictionary = _service.roll_batch(banner, state_before, 1, 424242)
	_check(bool(single.get("ok", false)) and (single.get("results", []) as Array).size() == 1, "roll: single pull accepted")
	var integral_float: Dictionary = _service.roll_batch(banner, state_before, 10.0, 424242)
	_check(bool(integral_float.get("ok", false)) and (integral_float.get("results", []) as Array).size() == 10 and int(integral_float.get("count", 0)) == 10, "roll: integral float count accepted")

func _test_roll_validation() -> void:
	var banner := _make_banner()
	for bad_count in [0, -1, 101, 1.5, "1", null, true]:
		var result: Dictionary = _service.roll_batch(banner, _service.default_state(), bad_count, 1)
		_check(not bool(result.get("ok", true)), "validation: count %s rejected" % str(bad_count))
	var no_id := banner.duplicate(true)
	no_id["id"] = " "
	_check(not bool(_service.roll_batch(no_id, _service.default_state(), 1, 1).get("ok", true)), "validation: banner without id rejected")
	var bad_rates := banner.duplicate(true)
	bad_rates["rarity_rates"] = []
	_check(not bool(_service.roll_batch(bad_rates, _service.default_state(), 1, 1).get("ok", true)), "validation: bad rates rejected")
	var empty_pool := banner.duplicate(true)
	empty_pool["pool"] = []
	_check(not bool(_service.roll_batch(empty_pool, _service.default_state(), 1, 1).get("ok", true)), "validation: empty pool rejected")
	var no_matching_entries := banner.duplicate(true)
	no_matching_entries["pool"] = [{"hero_id": "gX", "rarity": "R"}]
	_check(not bool(_service.roll_batch(no_matching_entries, _service.default_state(), 1, 1).get("ok", true)), "validation: pool without rate-matching entries rejected")
	var max_batch: Dictionary = _service.roll_batch(banner, _service.default_state(), GachaService.MAX_BATCH, 1)
	_check(bool(max_batch.get("ok", false)) and (max_batch.get("results", []) as Array).size() == GachaService.MAX_BATCH, "validation: max batch 100 accepted")
	var failure: Dictionary = _service.roll_batch(banner, _service.default_state(), 0, 1)
	_check(not bool(failure.get("ok", true)) and not String(failure.get("error", "")).is_empty() and (failure.get("results", []) as Array).is_empty(), "validation: failure has error and empty results")

func _test_rarity_distribution() -> void:
	var banner := _make_banner({
		"rarity_rates": {"N": 50, "R": 35, "SR": 12, "SSR": 3},
		"duplicate_gold": {"N": 0, "R": 0, "SR": 0, "SSR": 0},
		"pool": [
			{"hero_id": "gN", "rarity": "N"},
			{"hero_id": "gR", "rarity": "R"},
			{"hero_id": "gSR", "rarity": "SR"},
			{"hero_id": "gSSR", "rarity": "SSR"}
		]
	})
	var counts := {"N": 0, "R": 0, "SR": 0, "SSR": 0}
	var state: Dictionary = _service.default_state()
	var total := 0
	for batch_index in range(20):
		var rolled: Dictionary = _service.roll_batch(banner, state, 100, 1000 + batch_index)
		_check(bool(rolled.get("ok", false)), "distribution: batch %d ok" % batch_index)
		state = rolled.get("state", state)
		for entry in (rolled.get("results", []) as Array):
			var rarity := String((entry as Dictionary).get("rarity", ""))
			if counts.has(rarity):
				counts[rarity] = int(counts[rarity]) + 1
			total += 1
	_check(total == 2000, "distribution: 2000 pulls made")
	var n_ratio := float(counts["N"]) / 2000.0
	var r_ratio := float(counts["R"]) / 2000.0
	var sr_ratio := float(counts["SR"]) / 2000.0
	var ssr_ratio := float(counts["SSR"]) / 2000.0
	_check(n_ratio > 0.43 and n_ratio < 0.57, "distribution: N near 50%% (got %.3f)" % n_ratio)
	_check(r_ratio > 0.29 and r_ratio < 0.41, "distribution: R near 35%% (got %.3f)" % r_ratio)
	_check(sr_ratio > 0.08 and sr_ratio < 0.17, "distribution: SR near 12%% (got %.3f)" % sr_ratio)
	_check(ssr_ratio > 0.01 and ssr_ratio < 0.06, "distribution: SSR near 3%% (got %.3f)" % ssr_ratio)
	# Внутри редкости выбирается герой из пула этой редкости.
	var mixed_banner := _make_banner({
		"rarity_rates": {"N": 100},
		"pool": [
			{"hero_id": "gN1", "rarity": "N"},
			{"hero_id": "gN2", "rarity": "N"},
			{"hero_id": "gN3", "rarity": "N"}
		]
	})
	var seen := {}
	for seed_value in range(1, 31):
		var rolled: Dictionary = _service.roll_batch(mixed_banner, _service.default_state(), 10, seed_value)
		for entry in (rolled.get("results", []) as Array):
			seen[String((entry as Dictionary).get("hero_id", ""))] = true
	_check(seen.size() == 3 and seen.has("gN1") and seen.has("gN2") and seen.has("gN3"), "distribution: all pool entries reachable")

func _test_sr_pity_guarantee() -> void:
	var banner := _make_banner({
		"rarity_rates": {"N": 90, "SR": 10},
		"pity": {"sr_plus_pulls": 5, "ssr_pulls": 0},
		"pool": [
			{"hero_id": "gN", "rarity": "N"},
			{"hero_id": "gSR", "rarity": "SR"}
		]
	})
	var state := {"total_pulls": 4, "banners": {"test_banner": {"pulls_since_sr_plus": 4, "pulls_since_ssr": 0}}, "duplicates": {}}
	var snapshot := JSON.stringify(state)
	var rolled: Dictionary = _service.roll_batch(banner, state, 1, 7)
	_check(bool(rolled.get("ok", false)), "sr pity: roll ok")
	var results: Array = rolled.get("results", [])
	_check(results.size() == 1, "sr pity: one result")
	if results.size() == 1:
		var entry: Dictionary = results[0]
		_check(String(entry.get("rarity", "")) == "SR", "sr pity: forced SR rarity")
		_check(String(entry.get("hero_id", "")) == "gSR", "sr pity: SR hero picked")
		_check(String(entry.get("pity", "")) == "sr_plus", "sr pity: marker sr_plus")
	var after: Dictionary = rolled.get("state", {})
	_check(JSON.stringify(state) == snapshot, "sr pity: input state not mutated")
	var counters: Dictionary = (after.get("banners", {}) as Dictionary).get("test_banner", {})
	_check(int(counters.get("pulls_since_sr_plus", -1)) == 0, "sr pity: sr counter reset")
	_check(int(counters.get("pulls_since_ssr", -1)) == 1, "sr pity: ssr counter incremented")
	_check(int(after.get("total_pulls", 0)) == 5, "sr pity: total pulls incremented")
	# До порога pity не срабатывает.
	var below_state := {"total_pulls": 3, "banners": {"test_banner": {"pulls_since_sr_plus": 3, "pulls_since_ssr": 0}}, "duplicates": {}}
	var below: Dictionary = _service.roll_batch(banner, below_state, 1, 7)
	var below_entry: Dictionary = (below.get("results", []) as Array)[0]
	_check(String(below_entry.get("pity", "x")) == "", "sr pity: not triggered below threshold")
	# Счётчики растут на N и сбрасываются на SR; сброс ssr-счётчика на SSR.
	var n_or_sr: Dictionary = _service.roll_batch(banner, _service.default_state(), 1, 3)
	var n_state: Dictionary = n_or_sr.get("state", {})
	var n_counters: Dictionary = (n_state.get("banners", {}) as Dictionary).get("test_banner", {})
	var first_entry: Dictionary = (n_or_sr.get("results", []) as Array)[0]
	if String(first_entry.get("rarity", "")) == "N":
		_check(int(n_counters.get("pulls_since_sr_plus", -1)) == 1 and int(n_counters.get("pulls_since_ssr", -1)) == 1, "sr pity: N increments both counters")
	else:
		_check(int(n_counters.get("pulls_since_sr_plus", -1)) == 0 and int(n_counters.get("pulls_since_ssr", -1)) == 1, "sr pity: SR resets sr counter increments ssr counter")
	# Pity SR+ выбирает только SR+ (SSR тоже подходит).
	var mixed_pity := _make_banner({
		"rarity_rates": {"N": 1000, "SR": 5, "SSR": 5},
		"pity": {"sr_plus_pulls": 2, "ssr_pulls": 0},
		"pool": [
			{"hero_id": "gN", "rarity": "N"},
			{"hero_id": "gSR", "rarity": "SR"},
			{"hero_id": "gSSR", "rarity": "SSR"}
		]
	})
	var mixed_state := {"total_pulls": 1, "banners": {"test_banner": {"pulls_since_sr_plus": 1, "pulls_since_ssr": 1}}, "duplicates": {}}
	for seed_value in range(1, 21):
		var mixed_roll: Dictionary = _service.roll_batch(mixed_pity, mixed_state, 1, seed_value)
		var mixed_entry: Dictionary = (mixed_roll.get("results", []) as Array)[0]
		var rarity := String(mixed_entry.get("rarity", ""))
		_check(rarity == "SR" or rarity == "SSR", "sr pity+: forced result is SR+ (seed %d got %s)" % [seed_value, rarity])
		_check(String(mixed_entry.get("pity", "")) == "sr_plus", "sr pity+: marker sr_plus (seed %d)" % seed_value)

func _test_ssr_pity_guarantee() -> void:
	var banner := _make_banner({
		"rarity_rates": {"N": 500, "SR": 100, "SSR": 1},
		"pity": {"sr_plus_pulls": 0, "ssr_pulls": 5},
		"pool": [
			{"hero_id": "gN", "rarity": "N"},
			{"hero_id": "gSR", "rarity": "SR"},
			{"hero_id": "gSSR", "rarity": "SSR"}
		]
	})
	var state := {"total_pulls": 4, "banners": {"test_banner": {"pulls_since_sr_plus": 0, "pulls_since_ssr": 4}}, "duplicates": {}}
	var rolled: Dictionary = _service.roll_batch(banner, state, 1, 11)
	_check(bool(rolled.get("ok", false)), "ssr pity: roll ok")
	var entry: Dictionary = (rolled.get("results", []) as Array)[0]
	_check(String(entry.get("rarity", "")) == "SSR" and String(entry.get("hero_id", "")) == "gSSR", "ssr pity: forced SSR")
	_check(String(entry.get("pity", "")) == "ssr", "ssr pity: marker ssr")
	var counters: Dictionary = ((rolled.get("state", {}) as Dictionary).get("banners", {}) as Dictionary).get("test_banner", {})
	_check(int(counters.get("pulls_since_sr_plus", -1)) == 0 and int(counters.get("pulls_since_ssr", -1)) == 0, "ssr pity: both counters reset")
	# SSR pity имеет приоритет над SR+ pity в один и тот же призыв.
	var both := _make_banner({
		"rarity_rates": {"N": 100, "SR": 50, "SSR": 1},
		"pity": {"sr_plus_pulls": 3, "ssr_pulls": 3},
		"pool": [
			{"hero_id": "gN", "rarity": "N"},
			{"hero_id": "gSR", "rarity": "SR"},
			{"hero_id": "gSSR", "rarity": "SSR"}
		]
	})
	var both_state := {"total_pulls": 2, "banners": {"test_banner": {"pulls_since_sr_plus": 2, "pulls_since_ssr": 2}}, "duplicates": {}}
	var both_rolled: Dictionary = _service.roll_batch(both, both_state, 1, 5)
	var both_entry: Dictionary = (both_rolled.get("results", []) as Array)[0]
	_check(String(both_entry.get("rarity", "")) == "SSR" and String(both_entry.get("pity", "")) == "ssr", "pity priority: SSR wins over SR+ when both due")

func _test_pity_gaps_over_sequence() -> void:
	var banner := _real_banner()
	if banner.is_empty():
		return
	var state: Dictionary = _service.default_state()
	var pull_index := 0
	var last_sr_plus := 0
	var last_ssr := 0
	var max_sr_gap := 0
	var max_ssr_gap := 0
	var sr_plus_total := 0
	var ssr_total := 0
	var pool_rarities := _pool_rarity_map(banner)
	for batch_index in range(50):
		var rolled: Dictionary = _service.roll_batch(banner, state, 10, 7000 + batch_index)
		_check(bool(rolled.get("ok", false)), "sequence: batch %d ok" % batch_index)
		state = rolled.get("state", state)
		for entry in (rolled.get("results", []) as Array):
			pull_index += 1
			var rarity := String((entry as Dictionary).get("rarity", ""))
			var hero_id := String((entry as Dictionary).get("hero_id", ""))
			_check(String(pool_rarities.get(hero_id, "")) == rarity, "sequence: hero/rarity pool consistency at %d" % pull_index)
			var rank := GachaService.RARITIES.find(rarity)
			if rank >= GachaService.RARITIES.find("SR"):
				sr_plus_total += 1
				var sr_gap := pull_index - last_sr_plus
				if sr_gap > max_sr_gap:
					max_sr_gap = sr_gap
				last_sr_plus = pull_index
			if rank >= GachaService.RARITIES.find("SSR"):
				ssr_total += 1
				var ssr_gap := pull_index - last_ssr
				if ssr_gap > max_ssr_gap:
					max_ssr_gap = ssr_gap
				last_ssr = pull_index
			if String((entry as Dictionary).get("pity", "")) == "sr_plus":
				_check(rank >= GachaService.RARITIES.find("SR"), "sequence: sr_plus marker implies SR+ at %d" % pull_index)
			if String((entry as Dictionary).get("pity", "")) == "ssr":
				_check(rank >= GachaService.RARITIES.find("SSR"), "sequence: ssr marker implies SSR at %d" % pull_index)
	_check(pull_index == 500, "sequence: 500 pulls total")
	_check(sr_plus_total > 40 and ssr_total >= 1, "sequence: SR+ and SSR occurred (%d / %d)" % [sr_plus_total, ssr_total])
	_check(max_sr_gap <= 10, "sequence: SR+ gap never exceeds 10 (max %d)" % max_sr_gap)
	_check(max_ssr_gap <= 80, "sequence: SSR gap never exceeds 80 (max %d)" % max_ssr_gap)
	_check(int(state.get("total_pulls", 0)) == 500, "sequence: total_pulls 500")

func _test_independent_banner_counters() -> void:
	var banner_a := _make_banner({"id": "banner_a"})
	var banner_b := _make_banner({"id": "banner_b", "rarity_rates": {"N": 100}, "pity": {"sr_plus_pulls": 0, "ssr_pulls": 0}})
	var state: Dictionary = _service.default_state()
	var first: Dictionary = _service.roll_batch(banner_a, state, 3, 21)
	_check(bool(first.get("ok", false)), "banners: roll A ok")
	var after_a: Dictionary = first.get("state", {})
	var second: Dictionary = _service.roll_batch(banner_b, after_a, 2, 22)
	_check(bool(second.get("ok", false)), "banners: roll B ok")
	var after_b: Dictionary = second.get("state", {})
	var banners: Dictionary = after_b.get("banners", {})
	_check(banners.has("banner_a") and banners.has("banner_b"), "banners: both counters stored")
	_check(int((banners["banner_a"] as Dictionary).get("pulls_since_sr_plus", -1)) == 3, "banners: A counter untouched by B")
	_check(int((banners["banner_b"] as Dictionary).get("pulls_since_sr_plus", -1)) == 2, "banners: B counter tracked separately")
	_check(int(after_b.get("total_pulls", 0)) == 5, "banners: total pulls accumulated")

func _test_state_preservation_and_overflow() -> void:
	var banner := _make_banner()
	var state := {"total_pulls": 10, "banners": {}, "duplicates": {"h001": 3, "g101": 1}}
	var rolled: Dictionary = _service.roll_batch(banner, state, 2, 31)
	var after: Dictionary = rolled.get("state", {})
	var duplicates: Dictionary = after.get("duplicates", {})
	_check(int(duplicates.get("h001", -1)) == 3 and int(duplicates.get("g101", -1)) == 1, "state: duplicates preserved by roll_batch")
	_check(int(after.get("total_pulls", 0)) == 12, "state: total_pulls continues from existing")
	var overflow_state := {"total_pulls": 2147483647, "banners": {}, "duplicates": {}}
	var overflow: Dictionary = _service.roll_batch(banner, overflow_state, 1, 1)
	_check(not bool(overflow.get("ok", true)) and String(overflow.get("error", "")).contains("переполнение"), "overflow: total_pulls overflow rejected")
	var invalid_state := "broken"
	var roll_invalid: Dictionary = _service.roll_batch(banner, invalid_state, 1, 1)
	_check(bool(roll_invalid.get("ok", false)) and int((roll_invalid.get("state", {}) as Dictionary).get("total_pulls", 0)) == 1, "state: invalid state treated as default")
	# Незатронутые счётчики другого баннера сохраняются.
	var other_state := {"total_pulls": 9, "banners": {"other_banner": {"pulls_since_sr_plus": 4, "pulls_since_ssr": 5}}, "duplicates": {}}
	var other_roll: Dictionary = _service.roll_batch(banner, other_state, 2, 41)
	_check(bool(other_roll.get("ok", false)), "state: roll with other banner ok")
	var other_after: Dictionary = other_roll.get("state", {})
	var other_banners: Dictionary = other_after.get("banners", {})
	_check(other_banners.has("other_banner") and other_banners.has("test_banner"), "state: other banner counter preserved")
	_check(int((other_banners.get("other_banner", {}) as Dictionary).get("pulls_since_sr_plus", -1)) == 4 and int((other_banners.get("other_banner", {}) as Dictionary).get("pulls_since_ssr", -1)) == 5, "state: other banner counters unchanged")
	_check(int(other_after.get("total_pulls", 0)) == 11, "state: total_pulls adds to existing")
	# Переполнение int32 счётчика pity отклоняется без коммита состояния.
	var overflow_banner := _make_banner({
		"rarity_rates": {"N": 100},
		"pity": {"sr_plus_pulls": 0, "ssr_pulls": 0},
		"pool": [{"hero_id": "gN", "rarity": "N"}]
	})
	var overflow_banner_state := {"total_pulls": 0, "banners": {"test_banner": {"pulls_since_sr_plus": 2147483647, "pulls_since_ssr": 2147483647}}, "duplicates": {}}
	var overflow_banner_snapshot := JSON.stringify(overflow_banner_state)
	var pity_overflow: Dictionary = _service.roll_batch(overflow_banner, overflow_banner_state, 1, 5)
	_check(not bool(pity_overflow.get("ok", true)) and String(pity_overflow.get("error", "")).contains("переполнение"), "state: pity counter int32 overflow rejected")
	_check(JSON.stringify(overflow_banner_state) == overflow_banner_snapshot, "state: pity overflow does not mutate input")
	var near_limit_state := {"total_pulls": 0, "banners": {"test_banner": {"pulls_since_sr_plus": 2147483646, "pulls_since_ssr": 2147483646}}, "duplicates": {}}
	var near_limit: Dictionary = _service.roll_batch(overflow_banner, near_limit_state, 1, 5)
	_check(bool(near_limit.get("ok", false)), "state: counter reaching int32 max accepted")
	if bool(near_limit.get("ok", false)):
		var near_counters: Dictionary = ((near_limit.get("state", {}) as Dictionary).get("banners", {}) as Dictionary).get("test_banner", {})
		_check(int(near_counters.get("pulls_since_sr_plus", -1)) == 2147483647 and int(near_counters.get("pulls_since_ssr", -1)) == 2147483647, "state: counters at int32 max stored")
		var after_limit: Dictionary = _service.roll_batch(overflow_banner, near_limit.get("state", {}), 1, 6)
		_check(not bool(after_limit.get("ok", true)), "state: next pull after int32 max rejected")