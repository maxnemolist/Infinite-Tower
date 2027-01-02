extends RefCounted
## UnifiedSummonService — доменный сервис единого общего призыва (этап N3a).
## Чистая детерминированная логика без UI, файлов, сохранений и системных часов.
##
## Один общий пул из трёх категорий:
##  - `fighter`     — бойцы (авторские герои + временный legacy-пул шаблонов);
##  - `worker`      — авторские персонажи с рабочей профессией;
##  - `unprofessed` — авторские персонажи без профессии.
## Сначала по весам категорий выбирается категория, затем редкость по `rarity_rates`
## (только доступные в категории редкости), затем равновероятно запись пула.
## Pity: `sr_plus_pulls` подряд без SR+ → гарантированный SR+ (из пула бойцов,
## т.к. у не-бойцов редкости только N/R); `ssr_pulls` без SSR → гарантированный SSR.
## RNG — `RandomNumberGenerator` с явным seed; одинаковые входы дают одинаковый
## результат. Входные словари не мутируются. `character_id` результата — id
## выпавшего персонажа (герой `g101`/`magnus` или гражданин `cit_*`).

const RARITIES := ["N", "R", "SR", "SSR"]
const CATEGORIES := ["fighter", "worker", "unprofessed"]
const PITY_SR_PLUS := "sr_plus"
const PITY_SSR := "ssr"
const MAX_BATCH := 100
const MAX_SEED_SALT_LENGTH := 64

func default_state() -> Dictionary:
	return {"total_pulls": 0, "pulls_since_sr_plus": 0, "pulls_since_ssr": 0}

## Мягкая нормализация состояния (загрузка из сохранения, защита от неполных данных).
func normalize_state(raw: Variant) -> Dictionary:
	var state := default_state()
	if typeof(raw) != TYPE_DICTIONARY:
		return state
	var source: Dictionary = raw
	for field in ["total_pulls", "pulls_since_sr_plus", "pulls_since_ssr"]:
		var value: Variant = source.get(field, 0)
		if _is_nonneg_int32(value):
			state[field] = int(value)
	return state

func banner_pity(state: Variant) -> Dictionary:
	var normalized := normalize_state(state)
	return {
		"total_pulls": int(normalized["total_pulls"]),
		"pulls_since_sr_plus": int(normalized["pulls_since_sr_plus"]),
		"pulls_since_ssr": int(normalized["pulls_since_ssr"])
	}

## Детерминированный seed призыва от world_seed, счётчика призывов и дня гильдии.
func derive_seed(world_seed: int, total_pulls: int, guild_time: int, salt: String = "zov_call") -> int:
	var safe_salt := salt.strip_edges()
	if safe_salt.length() > MAX_SEED_SALT_LENGTH:
		safe_salt = safe_salt.substr(0, MAX_SEED_SALT_LENGTH)
	var text := "%s|%d|%d|%d" % [safe_salt, world_seed, total_pulls, guild_time]
	var h := 2166136261
	for index in range(text.length()):
		h = h ^ text.unicode_at(index)
		h = (h * 16777619) & 0xFFFFFFFF
	var value := h & 0x7fffffff
	return value if value != 0 else 1

## Разыгрывает `count` призывов единого пула.
## `config`: секция `summon` экономики (id, pity, category_weights, rarity_rates).
## `pool`: `{category: [{id, rarity, ...}]}` — записи пула по категориям.
## Возвращает `{ok, error, results, state, seed, count}`; `results[i]` =
## `{slot, category, character_id, rarity, pity}`.
func roll_batch(config: Dictionary, pool: Dictionary, state: Variant, count: Variant, seed: int) -> Dictionary:
	var batch_count := _resolve_count(count)
	if batch_count < 0:
		return _fail("count должен быть целым в диапазоне 1..%d" % MAX_BATCH)
	var pity := _dict_or_empty(config.get("pity", {}))
	var sr_pity := int(_nonneg_or_zero(pity.get("sr_plus_pulls", 0)))
	var ssr_pity := int(_nonneg_or_zero(pity.get("ssr_pulls", 0)))
	var raw_rates: Variant = config.get("rarity_rates", null)
	if typeof(raw_rates) != TYPE_DICTIONARY:
		return _fail("rarity_rates должен быть объектом")
	var rates: Dictionary = raw_rates
	var raw_weights: Variant = config.get("category_weights", null)
	if typeof(raw_weights) != TYPE_DICTIONARY:
		return _fail("category_weights должен быть объектом")
	var weights: Dictionary = raw_weights
	# Пул по категориям и редкостям: {category: {rarity: [entries]}}.
	var by_category := {}
	for category in CATEGORIES:
		var raw_entries: Variant = pool.get(category, null)
		if typeof(raw_entries) != TYPE_ARRAY:
			continue
		var by_rarity := {}
		for raw_entry in (raw_entries as Array):
			if typeof(raw_entry) != TYPE_DICTIONARY:
				continue
			var entry: Dictionary = raw_entry
			var entry_id := String(entry.get("id", "")).strip_edges()
			var rarity := String(entry.get("rarity", "")).strip_edges()
			if entry_id.is_empty() or not RARITIES.has(rarity):
				continue
			if int(_nonneg_or_zero(weights.get(category, 0))) <= 0:
				continue
			if int(_nonneg_or_zero(rates.get(rarity, 0))) <= 0:
				continue
			if not by_rarity.has(rarity):
				by_rarity[rarity] = []
			(by_rarity[rarity] as Array).append({"id": entry_id, "category": category})
		if not by_rarity.is_empty():
			by_category[category] = by_rarity
	if by_category.is_empty():
		return _fail("в едином пуле нет доступных записей (проверьте веса категорий/редкостей)")
	var state_copy := normalize_state(state)
	var total_before := int(state_copy["total_pulls"])
	if total_before > 2147483647 - batch_count:
		return _fail("переполнение счётчика призывов")
	var sr_counter := int(state_copy["pulls_since_sr_plus"])
	var ssr_counter := int(state_copy["pulls_since_ssr"])
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var results: Array = []
	for slot in range(batch_count):
		var next_sr := sr_counter + 1
		var next_ssr := ssr_counter + 1
		var picked := {}
		var pity_marker := ""
		if ssr_pity > 0 and next_ssr >= ssr_pity:
			var forced_ssr := _pick_forced(rng, by_category, ["SSR"], rates, weights)
			if not forced_ssr.is_empty():
				picked = forced_ssr
				pity_marker = PITY_SSR
		if picked.is_empty() and sr_pity > 0 and next_sr >= sr_pity:
			var forced_sr := _pick_forced(rng, by_category, ["SR", "SSR"], rates, weights)
			if not forced_sr.is_empty():
				picked = forced_sr
				pity_marker = PITY_SR_PLUS
		if picked.is_empty():
			var category := _weighted_category(rng, by_category, weights)
			if category.is_empty():
				return _fail("не удалось выбрать категорию призыва")
			var category_rarities: Array = []
			var category_by_rarity: Dictionary = by_category[category]
			for rarity in RARITIES:
				if category_by_rarity.has(rarity):
					category_rarities.append(rarity)
			var rarity := _weighted_key(rng, category_rarities, rates)
			if rarity.is_empty():
				return _fail("не удалось выбрать редкость призыва")
			var entries: Array = category_by_rarity[rarity]
			picked = {"id": String((entries[_uniform_index(rng, entries.size())] as Dictionary)["id"]), "category": category, "rarity": rarity}
		var rarity_picked := String(picked.get("rarity", ""))
		if not RARITIES.has(rarity_picked):
			return _fail("не удалось выбрать редкость призыва")
		var rank := RARITIES.find(rarity_picked)
		if rank >= RARITIES.find("SSR"):
			ssr_counter = 0
			sr_counter = 0
		elif rank >= RARITIES.find("SR"):
			ssr_counter += 1
			sr_counter = 0
		else:
			ssr_counter += 1
			sr_counter += 1
		if sr_counter > 2147483647 or ssr_counter > 2147483647:
			return _fail("переполнение счётчика pity")
		results.append({
			"slot": slot,
			"category": String(picked.get("category", "")),
			"character_id": String(picked.get("id", "")),
			"rarity": rarity_picked,
			"pity": pity_marker
		})
	state_copy["total_pulls"] = total_before + batch_count
	state_copy["pulls_since_sr_plus"] = sr_counter
	state_copy["pulls_since_ssr"] = ssr_counter
	return {"ok": true, "error": "", "results": results, "state": state_copy, "seed": seed, "count": batch_count}

## Шансы для UI (проценты, детерминированно из конфига/пула; без RNG).
## Возвращает `{categories: [{id, weight, chance_percent}], by_category: {cat:
## [{rarity, chance_percent}]}, overall: [{rarity, chance_percent}], pity: {...}}`.
func odds_view(config: Dictionary, pool: Dictionary) -> Dictionary:
	var rates := _dict_or_empty(config.get("rarity_rates", {}))
	var weights := _dict_or_empty(config.get("category_weights", {}))
	var categories: Array = []
	var by_category := {}
	var overall := {}
	for rarity in RARITIES:
		overall[rarity] = 0.0
	var available := {}
	var total_weight := 0.0
	for category in CATEGORIES:
		var raw_entries: Variant = pool.get(category, null)
		if typeof(raw_entries) != TYPE_ARRAY or (raw_entries as Array).is_empty():
			continue
		var weight := float(maxi(0, int(_nonneg_or_zero(weights.get(category, 0)))))
		if weight <= 0.0:
			continue
		# Как и в roll_batch: доступность редкости в категории определяется
		# наличием хотя бы одной записи; ставка редкости учитывается один раз
		# (число записей редкости не искажает шансы).
		var available_rarities := {}
		for raw_entry in (raw_entries as Array):
			if typeof(raw_entry) != TYPE_DICTIONARY:
				continue
			var rarity := String((raw_entry as Dictionary).get("rarity", "")).strip_edges()
			if not RARITIES.has(rarity):
				continue
			if float(maxi(0, int(_nonneg_or_zero(rates.get(rarity, 0))))) <= 0.0:
				continue
			available_rarities[rarity] = true
		if available_rarities.is_empty():
			continue
		var rarity_weight := {}
		var rarity_total := 0.0
		for rarity in RARITIES:
			if not available_rarities.has(rarity):
				continue
			var rate := float(maxi(0, int(_nonneg_or_zero(rates.get(rarity, 0)))))
			rarity_weight[rarity] = rate
			rarity_total += rate
		if rarity_total <= 0.0:
			continue
		available[category] = true
		total_weight += weight
		by_category[category] = {"weight": weight, "rarity_weight": rarity_weight, "rarity_total": rarity_total, "weight_sum": 0.0}
	for category in by_category.keys():
		(by_category[category] as Dictionary)["weight_sum"] = total_weight
	var category_list: Array = []
	for category in CATEGORIES:
		if not available.has(category):
			continue
		var data: Dictionary = by_category[category]
		var category_chance := 0.0 if total_weight <= 0.0 else float(data["weight"]) / total_weight * 100.0
		category_list.append({"id": category, "weight": int(data["weight"]), "chance_percent": snappedf(category_chance, 0.1)})
		var rarity_list: Array = []
		for rarity in RARITIES:
			var rarity_weight: Dictionary = data["rarity_weight"]
			if not rarity_weight.has(rarity):
				continue
			var share := float(rarity_weight[rarity]) / float(data["rarity_total"]) * 100.0
			rarity_list.append({"rarity": rarity, "chance_percent": snappedf(share, 0.1)})
			overall[rarity] = float(overall[rarity]) + category_chance * share / 100.0
		by_category[category] = rarity_list
	var overall_list: Array = []
	for rarity in RARITIES:
		overall_list.append({"rarity": rarity, "chance_percent": snappedf(float(overall[rarity]), 0.1)})
	return {
		"categories": category_list,
		"by_category": by_category,
		"overall": overall_list,
		"pity": {
			"sr_plus_pulls": int(_nonneg_or_zero(_dict_or_empty(config.get("pity", {})).get("sr_plus_pulls", 0))),
			"ssr_pulls": int(_nonneg_or_zero(_dict_or_empty(config.get("pity", {})).get("ssr_pulls", 0)))
		}
	}

## Проверка конфигурации призыва (для валидации/тестов): {ok, error}.
func validate_config(config: Variant) -> Dictionary:
	if typeof(config) != TYPE_DICTIONARY:
		return {"ok": false, "error": "конфиг призыва должен быть объектом"}
	var source: Dictionary = config
	if String(source.get("id", "")).strip_edges().is_empty():
		return {"ok": false, "error": "у призыва нет id"}
	for field in ["single_cost", "multi_cost"]:
		if not _is_positive_int32(source.get(field, null)):
			return {"ok": false, "error": "%s должен быть положительным целым" % field}
	if not _is_positive_int32(source.get("multi_count", null)) or int(source.get("multi_count", 0)) > MAX_BATCH:
		return {"ok": false, "error": "multi_count должен быть целым 1..%d" % MAX_BATCH}
	for map_label in ["rarity_rates", "category_weights", "sparks_by_rarity"]:
		var raw_map: Variant = source.get(map_label, null)
		if typeof(raw_map) != TYPE_DICTIONARY or (raw_map as Dictionary).is_empty():
			return {"ok": false, "error": "%s пуст" % map_label}
		var total := 0
		for key in (raw_map as Dictionary).keys():
			if not _is_nonneg_int32((raw_map as Dictionary)[key]):
				return {"ok": false, "error": "%s.%s должен быть неотрицательным целым" % [map_label, String(key)]}
			total += int((raw_map as Dictionary)[key])
		if total <= 0:
			return {"ok": false, "error": "%s: сумма должна быть положительной" % map_label}
	var raw_pity: Variant = source.get("pity", null)
	if raw_pity != null:
		if typeof(raw_pity) != TYPE_DICTIONARY:
			return {"ok": false, "error": "pity должен быть объектом"}
		for pity_field in ["sr_plus_pulls", "ssr_pulls"]:
			var pity_value: Variant = (raw_pity as Dictionary).get(pity_field, 0)
			if not _is_nonneg_int32(pity_value):
				return {"ok": false, "error": "pity.%s должен быть неотрицательным целым" % pity_field}
	return {"ok": true, "error": ""}

func _weighted_category(rng: RandomNumberGenerator, by_category: Dictionary, weights: Dictionary) -> String:
	var candidates: Array = []
	for category in CATEGORIES:
		if by_category.has(category):
			candidates.append(category)
	return _weighted_key(rng, candidates, weights)

## Принудительный выбор при pity: редкость из `allowed_rarities` (по ставкам),
## затем категория (по весам среди имеющих эту редкость), затем равновероятно запись.
func _pick_forced(rng: RandomNumberGenerator, by_category: Dictionary, allowed_rarities: Array, rates: Dictionary, weights: Dictionary) -> Dictionary:
	var rarity_candidates: Array = []
	for rarity in allowed_rarities:
		for category in CATEGORIES:
			if not by_category.has(category):
				continue
			var category_map: Dictionary = by_category[category]
			if category_map.has(rarity) and int(_nonneg_or_zero(rates.get(rarity, 0))) > 0:
				if not rarity_candidates.has(rarity):
					rarity_candidates.append(rarity)
				break
	if rarity_candidates.is_empty():
		return {}
	var rarity := _weighted_key(rng, rarity_candidates, rates)
	if rarity.is_empty():
		return {}
	var category_candidates: Array = []
	for category in CATEGORIES:
		if by_category.has(category) and (by_category[category] as Dictionary).has(rarity):
			category_candidates.append(category)
	var category := _weighted_key(rng, category_candidates, weights)
	if category.is_empty():
		return {}
	var entries: Array = (by_category[category] as Dictionary)[rarity]
	var entry: Dictionary = entries[_uniform_index(rng, entries.size())]
	return {"id": String(entry.get("id", "")), "category": category, "rarity": rarity}

func _weighted_key(rng: RandomNumberGenerator, candidates: Array, weights: Dictionary) -> String:
	var total := 0
	for raw in candidates:
		total += maxi(0, int(_nonneg_or_zero(weights.get(String(raw), 0))))
	if total <= 0:
		return ""
	var roll := rng.randf() * float(total)
	var cumulative := 0.0
	for raw in candidates:
		cumulative += float(maxi(0, int(_nonneg_or_zero(weights.get(String(raw), 0)))))
		if roll < cumulative:
			return String(raw)
	return String(candidates[candidates.size() - 1])

func _uniform_index(rng: RandomNumberGenerator, size: int) -> int:
	if size <= 1:
		return 0
	var index := int(floor(rng.randf() * float(size)))
	if index < 0:
		return 0
	if index >= size:
		return size - 1
	return index

func _dict_or_empty(value: Variant) -> Dictionary:
	return value if typeof(value) == TYPE_DICTIONARY else {}

func _nonneg_or_zero(value: Variant) -> int:
	if _is_nonneg_int32(value):
		return int(value)
	return 0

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
