extends RefCounted

## Доменный сервис призыва (Gacha / Summon): герои и обыватели.
## Детерминированная симуляция розыгрыша: редкость по весам баннера, выбор
## записи из пула редкости (`hero_id` для баннеров героев или `profession_id`
## для баннеров обывателей), счётчики pity на баннер. Не зависит от UI, файлов
## и сохранений; состояние передаётся и возвращается словарями, вход не
## мутируется. RNG — `RandomNumberGenerator` с явным seed, поэтому одинаковые
## seed/состояние дают одинаковые результаты.
## `pity_rarity` баннера (по умолчанию "SR") задаёт минимальную редкость,
## которую гарантирует счётчик `pulls_since_sr_plus` (для баннеров обывателей
## это "R": счётчик тот же, но порог — редкость R).

const RARITIES := ["N", "R", "SR", "SSR", "UR"]
const SR_RARITY := "SR"
const SSR_RARITY := "SSR"
const MAX_BATCH := 100

func default_state() -> Dictionary:
	return {
		"total_pulls": 0,
		"banners": {},
		"duplicates": {}
	}

# Мягкая нормализация состояния (для загрузки из сохранений и защиты от
# неполных данных): неверные поля заменяются значениями по умолчанию.
func normalize_state(raw: Variant) -> Dictionary:
	var state := default_state()
	if typeof(raw) != TYPE_DICTIONARY:
		return state
	var source: Dictionary = raw
	var total_value: Variant = source.get("total_pulls", 0)
	if _is_nonneg_int32(total_value):
		state["total_pulls"] = int(total_value)
	var raw_banners: Variant = source.get("banners", null)
	if typeof(raw_banners) == TYPE_DICTIONARY:
		var banners := {}
		for banner_key in (raw_banners as Dictionary).keys():
			var banner_id := String(banner_key).strip_edges()
			if banner_id.is_empty():
				continue
			var raw_entry: Variant = (raw_banners as Dictionary)[banner_key]
			if typeof(raw_entry) != TYPE_DICTIONARY:
				continue
			var entry_source: Dictionary = raw_entry
			var entry := {"pulls_since_sr_plus": 0, "pulls_since_ssr": 0}
			var sr_value: Variant = entry_source.get("pulls_since_sr_plus", 0)
			var ssr_value: Variant = entry_source.get("pulls_since_ssr", 0)
			if _is_nonneg_int32(sr_value):
				entry["pulls_since_sr_plus"] = int(sr_value)
			if _is_nonneg_int32(ssr_value):
				entry["pulls_since_ssr"] = int(ssr_value)
			banners[banner_id] = entry
		state["banners"] = banners
	var raw_duplicates: Variant = source.get("duplicates", null)
	if typeof(raw_duplicates) == TYPE_DICTIONARY:
		var duplicates := {}
		for hero_key in (raw_duplicates as Dictionary).keys():
			var hero_id := String(hero_key).strip_edges()
			var count_value: Variant = (raw_duplicates as Dictionary)[hero_key]
			if hero_id.is_empty() or not _is_nonneg_int32(count_value):
				continue
			duplicates[hero_id] = int(count_value)
		state["duplicates"] = duplicates
	return state

func banner_pity(banner_id: String, state: Dictionary) -> Dictionary:
	var normalized := normalize_state(state)
	var raw_banners: Variant = normalized.get("banners", {})
	if typeof(raw_banners) == TYPE_DICTIONARY and (raw_banners as Dictionary).has(banner_id):
		var entry: Variant = (raw_banners as Dictionary)[banner_id]
		if typeof(entry) == TYPE_DICTIONARY:
			return {
				"pulls_since_sr_plus": int((entry as Dictionary).get("pulls_since_sr_plus", 0)),
				"pulls_since_ssr": int((entry as Dictionary).get("pulls_since_ssr", 0))
			}
	return {"pulls_since_sr_plus": 0, "pulls_since_ssr": 0}

# Разыгрывает `count` призывов на баннере. Возвращает
# `{ok, error, results, state, seed, count}`; `results[i]` содержит
# `{slot, hero_id, rarity, pity}` для баннеров героев или
# `{slot, profession_id, rarity, pity}` для баннеров обывателей, где `pity` —
# `""` / `"sr_plus"` / `"ssr"`.
func roll_batch(banner: Dictionary, state: Variant, count: Variant, seed: int) -> Dictionary:
	var batch_count := _resolve_count(count)
	if batch_count < 0:
		return _fail("count должен быть целым в диапазоне 1..%d" % MAX_BATCH)
	var banner_id := String(banner.get("id", "")).strip_edges()
	if banner_id.is_empty():
		return _fail("у баннера нет id")
	var raw_rates: Variant = banner.get("rarity_rates", null)
	if typeof(raw_rates) != TYPE_DICTIONARY:
		return _fail("rarity_rates должен быть объектом")
	var rates: Dictionary = raw_rates
	var raw_pity: Variant = banner.get("pity", null)
	var sr_pity := 0
	var ssr_pity := 0
	if typeof(raw_pity) == TYPE_DICTIONARY:
		var pity_source: Dictionary = raw_pity
		if _is_nonneg_int32(pity_source.get("sr_plus_pulls", 0)):
			sr_pity = int(pity_source.get("sr_plus_pulls", 0))
		if _is_nonneg_int32(pity_source.get("ssr_pulls", 0)):
			ssr_pity = int(pity_source.get("ssr_pulls", 0))
	var pity_rarity := SR_RARITY
	var raw_pity_rarity: Variant = banner.get("pity_rarity", null)
	if typeof(raw_pity_rarity) == TYPE_STRING and RARITIES.has(String(raw_pity_rarity).strip_edges()):
		pity_rarity = String(raw_pity_rarity).strip_edges()
	var raw_pool: Variant = banner.get("pool", null)
	if typeof(raw_pool) != TYPE_ARRAY or (raw_pool as Array).is_empty():
		return _fail("pool должен быть непустым массивом")
	var pools_by_rarity := {}
	for rarity in RARITIES:
		if not rates.has(rarity) or not _is_positive_int32(rates[rarity]):
			continue
		var entries: Array = []
		for raw_entry in (raw_pool as Array):
			if typeof(raw_entry) != TYPE_DICTIONARY:
				continue
			var entry: Dictionary = raw_entry
			if String(entry.get("rarity", "")).strip_edges() != rarity:
				continue
			var hero_id := String(entry.get("hero_id", "")).strip_edges()
			if not hero_id.is_empty():
				entries.append({"id": hero_id, "profession": false})
				continue
			var profession_id := String(entry.get("profession_id", "")).strip_edges()
			if not profession_id.is_empty():
				entries.append({"id": profession_id, "profession": true})
		if not entries.is_empty():
			pools_by_rarity[rarity] = entries
	var available := _rarities_for_rank(pools_by_rarity, "N")
	var sr_candidates := _rarities_for_rank(pools_by_rarity, pity_rarity)
	var ssr_candidates := _rarities_for_rank(pools_by_rarity, SSR_RARITY)
	if available.is_empty():
		return _fail("в пуле баннера нет доступных редкостей")

	var state_copy := normalize_state(state)
	var total_before := int(state_copy.get("total_pulls", 0))
	if total_before > 2147483647 - batch_count:
		return _fail("переполнение счётчика призывов")
	var banners: Dictionary = (state_copy.get("banners", {}) as Dictionary).duplicate(true)
	var banner_counters: Dictionary = {"pulls_since_sr_plus": 0, "pulls_since_ssr": 0}
	var existing_counters: Variant = banners.get(banner_id, null)
	if typeof(existing_counters) == TYPE_DICTIONARY:
		var existing: Dictionary = existing_counters
		banner_counters["pulls_since_sr_plus"] = int(existing.get("pulls_since_sr_plus", 0))
		banner_counters["pulls_since_ssr"] = int(existing.get("pulls_since_ssr", 0))
	var sr_counter := int(banner_counters["pulls_since_sr_plus"])
	var ssr_counter := int(banner_counters["pulls_since_ssr"])
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var results: Array = []
	for slot in range(batch_count):
		var next_sr_counter := sr_counter + 1
		var next_ssr_counter := ssr_counter + 1
		var rarity := ""
		var pity_marker := ""
		if ssr_pity > 0 and next_ssr_counter >= ssr_pity and not ssr_candidates.is_empty():
			rarity = _weighted_pick(rng, ssr_candidates, rates)
			pity_marker = "ssr"
		elif sr_pity > 0 and next_sr_counter >= sr_pity and not sr_candidates.is_empty():
			rarity = _weighted_pick(rng, sr_candidates, rates)
			pity_marker = "sr_plus"
		else:
			rarity = _weighted_pick(rng, available, rates)
		if rarity.is_empty() or not pools_by_rarity.has(rarity):
			return _fail("не удалось выбрать редкость призыва")
		var pool_entries: Array = pools_by_rarity[rarity]
		var pick_index := int(floor(rng.randf() * float(pool_entries.size())))
		if pick_index < 0:
			pick_index = 0
		elif pick_index >= pool_entries.size():
			pick_index = pool_entries.size() - 1
		var picked_entry: Dictionary = pool_entries[pick_index]
		var picked_id := String(picked_entry.get("id", ""))
		var picked_is_profession := bool(picked_entry.get("profession", false))
		var rank := RARITIES.find(rarity)
		var pity_rank := RARITIES.find(pity_rarity)
		if pity_rank < 0:
			pity_rank = RARITIES.find(SR_RARITY)
		if rank >= RARITIES.find(SSR_RARITY):
			ssr_counter = 0
			sr_counter = 0
		elif rank >= pity_rank:
			ssr_counter += 1
			sr_counter = 0
		else:
			ssr_counter += 1
			sr_counter += 1
		if picked_is_profession:
			results.append({
				"slot": slot,
				"profession_id": picked_id,
				"rarity": rarity,
				"pity": pity_marker
			})
		else:
			results.append({
				"slot": slot,
				"hero_id": picked_id,
				"rarity": rarity,
				"pity": pity_marker
			})
		if sr_counter > 2147483647 or ssr_counter > 2147483647:
			return _fail("переполнение счётчика pity")
	banner_counters["pulls_since_sr_plus"] = sr_counter
	banner_counters["pulls_since_ssr"] = ssr_counter
	banners[banner_id] = banner_counters
	state_copy["banners"] = banners
	state_copy["total_pulls"] = total_before + batch_count
	return {
		"ok": true,
		"error": "",
		"results": results,
		"state": state_copy,
		"seed": seed,
		"count": batch_count
	}

func _rarities_for_rank(pools_by_rarity: Dictionary, min_rarity: String) -> Array:
	var min_rank := RARITIES.find(min_rarity)
	var result: Array = []
	for rarity in RARITIES:
		if RARITIES.find(rarity) >= min_rank and pools_by_rarity.has(rarity):
			result.append(rarity)
	return result

func _weighted_pick(rng: RandomNumberGenerator, candidates: Array, rates: Dictionary) -> String:
	var total := 0
	for rarity in candidates:
		total += int(rates.get(rarity, 0))
	if total <= 0:
		return ""
	var roll := rng.randf() * float(total)
	var cumulative := 0.0
	for rarity in candidates:
		cumulative += float(int(rates.get(rarity, 0)))
		if roll < cumulative:
			return String(rarity)
	return String(candidates[candidates.size() - 1])

func _resolve_count(raw: Variant) -> int:
	var value := -1
	if typeof(raw) == TYPE_INT:
		value = int(raw)
	elif typeof(raw) == TYPE_FLOAT:
		var number := float(raw)
		if is_finite(number) and number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0:
			value = int(number)
	if value < 1 or value > MAX_BATCH:
		return -1
	return value

func _is_nonneg_int32(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return int(value) >= 0 and int(value) <= 2147483647
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= 0.0 and number <= 2147483647.0
	return false

func _is_positive_int32(value: Variant) -> bool:
	return _is_nonneg_int32(value) and int(value) > 0

func _fail(message: String) -> Dictionary:
	return {"ok": false, "error": message, "results": [], "state": {}, "seed": 0, "count": 0}
