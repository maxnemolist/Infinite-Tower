extends SceneTree

## Офлайн-симулятор кампании с экономикой (runtime его не использует; при
## создании export_presets.cfg исключить tools/* и tests/* через exclude_filter).
## Запуск: Godot --headless --path . --script res://tools/campaign_sim.gd [-- --seeds=N --floors=N --no-buy --no-guild --solo-start --class=<id>]
##
## Режим по умолчанию (история): стартовая партия из 5 героев `data/heroes.json`
## и 100 золота, бой на каждом этаже (`BattleManager` с реальными правилами/
## каталогами), затем `GameSession.apply_battle_result` (награды золота/XP,
## прогрессия и ASI, списание израсходованных расходников, пополнение раз в 3
## этажа), при `--no-guild=false` — «День в гильдии» после каждой победы,
## перед боем — покупка настоев за золото (`--no-buy` отключает). Поражение
## завершает прогон seed'а (hardcore-оценка первого прохождения без откатов).
##
## Режим `--solo-start` (одиночный старт): новая игра с ОДНИМ случайно
## сгенерированным героем (seed инъектируется в `GameSession.new_game_seed`);
## этажи 1..solo_floor_limit — сольные (бой 1 героя против ослабленных врагов,
## призыв/состав/доска закрыты); после победы на рубеже гильдия открывается:
## симулятор тратит золото на призыв героев (`summon_heroes`, до отряда из 5),
## затем на настои, и продолжает групповые этажи solo_floor_limit+1..max_floors.
## `--class=<class_id>` ограничивает стартовых героев одним классом (seed
## подбирается так, чтобы генератор дал нужный класс).
##
## Сид боя: SEED_START + seed_offset * SEED_FLOOR_SPAN + floor_number
## (детерминированно; --floors ограничен SEED_FLOOR_SPAN - 1, чтобы не было
## коллизий между seed'ами и этажами).
## Раунды = вызовы advance(turn_interval); это ровно один раунд за вызов, пока
## turn_interval <= max_advance_delta и max_rounds_per_advance >= 1.
## Метрики: доля прогонов, дошедших до этажа N; побед на этаже с первой
## попытки; раунды, потери HP, гибели, касты/способности/расходники; покупки,
## траты, пополнения, награда разведки, золото, уровень и размер отряда на
## старте этажа; в solo-режиме — открытия гильдии, золото на рубеже, призывы.

const GameSession = preload("res://scripts/application/game_session.gd")
const BattleManager = preload("res://scripts/combat/battle_manager.gd")
const BattleRulesLoader = preload("res://scripts/infrastructure/battle_rules_loader.gd")
const HeroGenerator = preload("res://scripts/domain/heroes/hero_generator.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const HeroGeneratorConfigLoader = preload("res://scripts/infrastructure/hero_generator_config_loader.gd")
const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const MemorySaveRepository = preload("res://tools/memory_save_repository.gd")

const MAX_FLOORS := 12
const SEEDS := 20
const SEED_START := 1
const MAX_ROUNDS := 200
const ITEM_ID := "item_restoration_draught"
const MAX_ITEM_QUANTITY := 99
const MAX_PURCHASE_STEPS := 500
const SEED_FLOOR_SPAN := 1000
const SOLO_GAME_SEED_BASE := 900000
const SOLO_SUMMON_SEED_BASE := 3000000
const SOLO_MAX_SUMMON_STEPS := 12

var _rules: Dictionary = {}
var _no_buy := false
var _no_guild := false
var _item_price := 0
var _spent_total := 0

func _init() -> void:
	var seeds := SEEDS
	var max_floors := MAX_FLOORS
	var solo_start := false
	var class_filter := ""
	for argument in OS.get_cmdline_user_args():
		var text := String(argument)
		if text.begins_with("--seeds="):
			seeds = maxi(1, int(text.substr(8)))
		elif text.begins_with("--floors="):
			max_floors = maxi(1, int(text.substr(9)))
		elif text == "--no-buy":
			_no_buy = true
		elif text == "--no-guild":
			_no_guild = true
		elif text == "--solo-start":
			solo_start = true
		elif text.begins_with("--class="):
			class_filter = text.substr(8).strip_edges()
	if max_floors >= SEED_FLOOR_SPAN:
		printerr("campaign_sim: --floors must be < %d (seed formula)" % SEED_FLOOR_SPAN)
		quit(1)
		return
	var rules_loader = BattleRulesLoader.new()
	_rules = rules_loader.load_rules()
	if _rules.is_empty():
		printerr("campaign_sim: rules load failed: %s" % rules_loader.last_error)
		quit(1)
		return
	var interval_value: Variant = _rules.get("turn_interval", 0.85)
	var max_delta_value: Variant = _rules.get("max_advance_delta", 1.0)
	var max_rounds_value: Variant = _rules.get("max_rounds_per_advance", 4)
	if not _is_number(interval_value) or not _is_number(max_delta_value) or not _is_number(max_rounds_value):
		printerr("campaign_sim: rules lack numeric turn_interval/max_advance_delta/max_rounds_per_advance")
		quit(1)
		return
	if float(interval_value) <= 0.0 or float(interval_value) > float(max_delta_value) or int(max_rounds_value) < 1:
		printerr("campaign_sim: turn_interval must be in (0, max_advance_delta] and max_rounds_per_advance >= 1")
		quit(1)
		return
	var probe_session = GameSession.new("", MemorySaveRepository.new())
	if solo_start and class_filter.is_empty():
		probe_session.new_game_seed = SOLO_GAME_SEED_BASE + 1
	probe_session.load_or_create()
	if not _probe_ready(probe_session):
		printerr("campaign_sim: RPG catalogs or starting party with rpg/inventory unavailable")
		quit(1)
		return
	if solo_start and not class_filter.is_empty():
		if not _validate_class_filter(class_filter, probe_session):
			printerr("campaign_sim: unknown class %s" % class_filter)
			quit(1)
			return
	_item_price = _item_price_from_catalogs(probe_session.get_rpg_catalogs())
	if _item_price <= 0 and not _no_buy:
		printerr("campaign_sim: item %s price unavailable" % ITEM_ID)
		quit(1)
		return
	var run_ok := false
	if solo_start:
		run_ok = _run_solo(seeds, max_floors, class_filter)
	else:
		run_ok = _run(seeds, max_floors)
	quit(0 if run_ok else 1)

# Стартовая партия и каталоги должны быть реальными (не fallback-заглушкой):
# иначе метрики были бы правдоподобны, но неверны молча.
func _probe_ready(session) -> bool:
	if session.heroes.is_empty():
		return false
	var catalogs: Dictionary = session.get_rpg_catalogs()
	if catalogs.is_empty():
		return false
	for hero in session.heroes:
		if typeof(hero) != TYPE_DICTIONARY:
			return false
		if _potion_count(hero) < 0:
			return false
	return true

func _is_number(value: Variant) -> bool:
	return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT

func _validate_class_filter(class_filter: String, probe_session) -> bool:
	var loader = HeroGeneratorConfigLoader.new()
	var config: Dictionary = loader.load_config()
	return (config.get("class_ids", []) as Array).has(class_filter)

# --- Групповой режим (история, 5 героев) ------------------------------------

func _run(seeds: int, max_floors: int) -> bool:
	var turn_interval := float(_rules.get("turn_interval", 0.85))
	_spent_total = 0
	print("seeds=%d floors=%d buy=%s guild=%s price=%d" % [seeds, max_floors, str(not _no_buy), str(not _no_guild), _item_price])
	# Метрики по этажам (этаж N — индекс N - 1).
	var attempts: Array[int] = []
	var wins: Array[int] = []
	var rounds_sum: Array[int] = []
	var hp_loss_sum: Array[float] = []
	var deaths_sum: Array[int] = []
	var casts_sum: Array[int] = []
	var abil_sum: Array[int] = []
	var cons_sum: Array[int] = []
	var bought_sum: Array[int] = []
	var restock_sum: Array[int] = []
	var explore_sum: Array[int] = []
	var gold_pre_sum: Array[int] = []
	var level_sum: Array[float] = []
	for _floor_index in range(max_floors):
		attempts.append(0)
		wins.append(0)
		rounds_sum.append(0)
		hp_loss_sum.append(0.0)
		deaths_sum.append(0)
		casts_sum.append(0)
		abil_sum.append(0)
		cons_sum.append(0)
		bought_sum.append(0)
		restock_sum.append(0)
		explore_sum.append(0)
		gold_pre_sum.append(0)
		level_sum.append(0.0)
	var completed := 0
	var floor_reached_sum := 0
	var purchases_total := 0
	var restock_total := 0
	var explore_total := 0
	var spent_consumables_total := 0
	var final_gold_total := 0
	var final_level_sum := 0.0
	var timeout_total := 0
	# Групповой режим воспроизводит прежнюю кампанию: отряд из 5 героев
	# `data/heroes.json` (как старый сейв), 100 золота, этажи 1..12.
	var content_loader = HeroContentLoader.new()
	var legacy_party: Array[Dictionary] = content_loader.load_starting_party()
	if legacy_party.is_empty():
		printerr("campaign_sim: legacy party load failed: %s" % content_loader.last_error)
		return false
	for seed_offset in range(seeds):
		var session = GameSession.new("", MemorySaveRepository.new())
		session.load_or_create()
		session.heroes.clear()
		# Этап N2: активный отряд — 4 героя (MAX_PARTY_SIZE).
		for legacy_index in range(mini(legacy_party.size(), 4)):
			session.heroes.append(legacy_party[legacy_index].duplicate(true))
		session.reserve.clear()
		session.solo_start = false
		session.starter_seed = 0
		session.floor_number = 1
		session.gold = 100
		var reached_floor := 0
		var run_completed := false
		for floor_number in range(1, max_floors + 1):
			if session.heroes.is_empty():
				break
			var bought := 0
			if not _no_buy:
				bought = _buy_potions(session)
				purchases_total += bought
			gold_pre_sum[floor_number - 1] += int(session.gold)
			bought_sum[floor_number - 1] += bought
			var party_levels := 0.0
			for hero in session.heroes:
				party_levels += float(int(hero.get("level", 1)))
			level_sum[floor_number - 1] += party_levels / float(maxi(1, session.heroes.size()))
			attempts[floor_number - 1] += 1
			var battle = BattleManager.new(SEED_START + seed_offset * SEED_FLOOR_SPAN + floor_number)
			var counts := {"spell_cast": 0, "ability_used": 0, "consumable_used": 0, "hero_defeated": 0}
			battle.battle_event.connect(func(event: Dictionary) -> void:
				var event_type := String(event.get("type", ""))
				if counts.has(event_type):
					counts[event_type] = int(counts[event_type]) + 1
			)
			var outcome := {"victory": false}
			battle.battle_finished.connect(func(victory: bool) -> void:
				outcome["victory"] = victory
			)
			battle.setup(session.heroes, floor_number, _rules, session.get_rpg_catalogs())
			battle.start()
			var rounds := 0
			while not bool(battle.finished) and rounds < MAX_ROUNDS:
				battle.advance(turn_interval)
				rounds += 1
			rounds_sum[floor_number - 1] += rounds
			hp_loss_sum[floor_number - 1] += _hp_loss_percent(battle.party)
			deaths_sum[floor_number - 1] += int(counts["hero_defeated"])
			casts_sum[floor_number - 1] += int(counts["spell_cast"])
			abil_sum[floor_number - 1] += int(counts["ability_used"])
			cons_sum[floor_number - 1] += int(counts["consumable_used"])
			var victory := bool(battle.finished) and bool(outcome["victory"])
			if not victory and rounds >= MAX_ROUNDS and not bool(battle.finished):
				timeout_total += 1
			var usage: Dictionary = battle.get_rpg_consumable_usage()
			var result: Dictionary = session.apply_battle_result(victory, _rules, usage)
			spent_consumables_total += int(result.get("consumables_spent_total", 0))
			if not victory:
				break
			wins[floor_number - 1] += 1
			reached_floor = floor_number
			var granted := int(result.get("consumables_granted_total", 0))
			restock_sum[floor_number - 1] += granted
			restock_total += granted
			if not _no_guild:
				var guild_report: Dictionary = session.simulate_guild_cycle(1)
				var explore_gold := int(guild_report.get("exploration_gold", 0))
				explore_sum[floor_number - 1] += explore_gold
				explore_total += explore_gold
			if floor_number == max_floors:
				run_completed = true
		if run_completed:
			completed += 1
		floor_reached_sum += reached_floor
		final_gold_total += int(session.gold)
		var final_levels := 0.0
		for hero in session.heroes:
			final_levels += float(int(hero.get("level", 1)))
		final_level_sum += final_levels / float(maxi(1, session.heroes.size()))
	# Сводка.
	print("runs=%d completed=%d (%.1f%%) avg_floor_reached=%.2f timeouts=%d" % [
		seeds, completed, 100.0 * float(completed) / float(seeds), float(floor_reached_sum) / float(seeds), timeout_total
	])
	print("purchases=%d (avg/run %.2f) spent_gold=%d (avg %.1f) restock_granted=%d consumed=%d explore_gold=%d (avg/run %.1f)" % [
		purchases_total, float(purchases_total) / float(seeds), _spent_total, float(_spent_total) / float(seeds),
		restock_total, spent_consumables_total, explore_total, float(explore_total) / float(seeds)
	])
	print("final_gold_avg=%.1f final_level_avg=%.2f" % [float(final_gold_total) / float(seeds), final_level_sum / float(seeds)])
	print("floor | reach | win% | rounds | hp_loss% | deaths | casts | abil | cons | bought | restock | explore_gold | gold_pre | lvl")
	for floor_number in range(1, max_floors + 1):
		var index := floor_number - 1
		var count := maxi(1, attempts[index])
		print("%5d | %4d%% | %4d | %6.1f | %8.1f | %6.1f | %5.1f | %4.1f | %4.1f | %6.1f | %7.1f | %12.1f | %8.1f | %3.1f" % [
			floor_number,
			int(round(100.0 * float(attempts[index]) / float(seeds))),
			int(round(100.0 * float(wins[index]) / float(count))),
			float(rounds_sum[index]) / float(count),
			hp_loss_sum[index] / float(count),
			float(deaths_sum[index]) / float(count),
			float(casts_sum[index]) / float(count),
			float(abil_sum[index]) / float(count),
			float(cons_sum[index]) / float(count),
			float(bought_sum[index]) / float(count),
			float(restock_sum[index]) / float(count),
			float(explore_sum[index]) / float(count),
			float(gold_pre_sum[index]) / float(count),
			level_sum[index] / float(count)
		])
	return true

# --- Одиночный старт: 1 сгенерированный герой -> сольные этажи -> гильдия ---

func _run_solo(seeds: int, max_floors: int, class_filter: String) -> bool:
	var turn_interval := float(_rules.get("turn_interval", 0.85))
	var solo_limit := maxi(0, int(_rules.get("solo_floor_limit", 0)))
	_spent_total = 0
	var class_seeds := _class_seed_map(seeds, class_filter)
	if not class_filter.is_empty() and class_seeds.size() < seeds:
		printerr("campaign_sim: not enough deterministic seeds found for class %s" % class_filter)
		return false
	print("mode=solo_start seeds=%d floors=%d solo_limit=%d buy=%s guild=%s price=%d class=%s" % [
		seeds, max_floors, solo_limit, str(not _no_buy), str(not _no_guild), _item_price, class_filter if not class_filter.is_empty() else "random"
	])
	var attempts: Array[int] = []
	var wins: Array[int] = []
	var rounds_sum: Array[int] = []
	var hp_loss_sum: Array[float] = []
	var deaths_sum: Array[int] = []
	var casts_sum: Array[int] = []
	var abil_sum: Array[int] = []
	var cons_sum: Array[int] = []
	var bought_sum: Array[int] = []
	var restock_sum: Array[int] = []
	var explore_sum: Array[int] = []
	var gold_pre_sum: Array[int] = []
	var level_sum: Array[float] = []
	var party_size_sum: Array[float] = []
	var summon_sum: Array[int] = []
	for _floor_index in range(max_floors):
		attempts.append(0)
		wins.append(0)
		rounds_sum.append(0)
		hp_loss_sum.append(0.0)
		deaths_sum.append(0)
		casts_sum.append(0)
		abil_sum.append(0)
		cons_sum.append(0)
		bought_sum.append(0)
		restock_sum.append(0)
		explore_sum.append(0)
		gold_pre_sum.append(0)
		level_sum.append(0.0)
		party_size_sum.append(0.0)
		summon_sum.append(0)
	var completed := 0
	var floor_reached_sum := 0
	var unlocks := 0
	var gold_at_unlock_sum := 0
	var purchases_total := 0
	var restock_total := 0
	var explore_total := 0
	var spent_consumables_total := 0
	var final_gold_total := 0
	var final_level_sum := 0.0
	var final_party_sum := 0.0
	var timeout_total := 0
	var summons_total := 0
	var mission_gold_total := 0
	var mission_claims_total := 0
	var class_counts := {}
	var class_completed := {}
	for seed_offset in range(seeds):
		var session = GameSession.new("", MemorySaveRepository.new())
		session.new_game_seed = int(class_seeds[seed_offset])
		session.load_or_create()
		if session.heroes.is_empty():
			continue
		var starter_class := String(session.heroes[0].get("class", ""))
		class_counts[starter_class] = int(class_counts.get(starter_class, 0)) + 1
		var summon_counter := 0
		var reached_floor := 0
		var run_completed := false
		var unlocked_this_run := false
		for floor_number in range(1, max_floors + 1):
			if session.heroes.is_empty():
				break
			# Разблокировка гильдии: призыв героев в отряд (до 5), затем настои.
			var bought := 0
			var summoned := 0
			if not session.is_guild_locked():
				if not _no_buy:
					summoned = _summon_until_party_full(session, seed_offset, summon_counter)
					summon_counter += summoned
					summons_total += summoned
					bought = _buy_potions(session)
					purchases_total += bought
				else:
					summoned = _summon_until_party_full(session, seed_offset, summon_counter)
					summon_counter += summoned
					summons_total += summoned
			gold_pre_sum[floor_number - 1] += int(session.gold)
			bought_sum[floor_number - 1] += bought
			summon_sum[floor_number - 1] += summoned
			party_size_sum[floor_number - 1] += float(session.heroes.size())
			var party_levels := 0.0
			for hero in session.heroes:
				party_levels += float(int(hero.get("level", 1)))
			level_sum[floor_number - 1] += party_levels / float(maxi(1, session.heroes.size()))
			attempts[floor_number - 1] += 1
			var battle = BattleManager.new(SEED_START + seed_offset * SEED_FLOOR_SPAN + floor_number)
			var counts := {"spell_cast": 0, "ability_used": 0, "consumable_used": 0, "hero_defeated": 0}
			battle.battle_event.connect(func(event: Dictionary) -> void:
				var event_type := String(event.get("type", ""))
				if counts.has(event_type):
					counts[event_type] = int(counts[event_type]) + 1
			)
			var outcome := {"victory": false}
			battle.battle_finished.connect(func(victory: bool) -> void:
				outcome["victory"] = victory
			)
			battle.setup(session.heroes, floor_number, _rules, session.get_rpg_catalogs())
			battle.start()
			var rounds := 0
			while not bool(battle.finished) and rounds < MAX_ROUNDS:
				battle.advance(turn_interval)
				rounds += 1
			rounds_sum[floor_number - 1] += rounds
			hp_loss_sum[floor_number - 1] += _hp_loss_percent(battle.party)
			deaths_sum[floor_number - 1] += int(counts["hero_defeated"])
			casts_sum[floor_number - 1] += int(counts["spell_cast"])
			abil_sum[floor_number - 1] += int(counts["ability_used"])
			cons_sum[floor_number - 1] += int(counts["consumable_used"])
			var victory := bool(battle.finished) and bool(outcome["victory"])
			if not victory and rounds >= MAX_ROUNDS and not bool(battle.finished):
				timeout_total += 1
			var usage: Dictionary = battle.get_rpg_consumable_usage()
			var result: Dictionary = session.apply_battle_result(victory, _rules, usage)
			spent_consumables_total += int(result.get("consumables_spent_total", 0))
			if not victory:
				break
			wins[floor_number - 1] += 1
			reached_floor = floor_number
			var granted := int(result.get("consumables_granted_total", 0))
			restock_sum[floor_number - 1] += granted
			restock_total += granted
			if not _no_guild:
				var guild_report: Dictionary = session.simulate_guild_cycle(1)
				var explore_gold := int(guild_report.get("exploration_gold", 0))
				explore_sum[floor_number - 1] += explore_gold
				explore_total += explore_gold
			# После открытия гильдии игрок забирает награды выполненных заданий
			# (в одиночной фазе доска заказов закрыта — награды копятся).
			if not session.is_guild_locked():
				var claim: Dictionary = session.claim_completed_missions()
				if bool(claim.get("ok", false)):
					mission_gold_total += int(claim.get("total_gold", 0))
					mission_claims_total += 1
			if bool(result.get("guild_unlocked_now", false)):
				unlocked_this_run = true
				gold_at_unlock_sum += int(session.gold)
			if floor_number == max_floors:
				run_completed = true
		if unlocked_this_run:
			unlocks += 1
		if run_completed:
			completed += 1
			class_completed[starter_class] = int(class_completed.get(starter_class, 0)) + 1
		floor_reached_sum += reached_floor
		final_gold_total += int(session.gold)
		final_party_sum += float(session.heroes.size())
		var final_levels := 0.0
		for hero in session.heroes:
			final_levels += float(int(hero.get("level", 1)))
		final_level_sum += final_levels / float(maxi(1, session.heroes.size()))
	print("runs=%d completed=%d (%.1f%%) avg_floor_reached=%.2f timeouts=%d" % [
		seeds, completed, 100.0 * float(completed) / float(seeds), float(floor_reached_sum) / float(seeds), timeout_total
	])
	print("unlocks=%d gold_at_unlock_avg=%.1f summons=%d (avg/run %.2f) purchases=%d (avg/run %.2f) spent_gold=%d restock_granted=%d consumed=%d explore_gold=%d (avg/run %.1f) mission_gold=%d (claims avg/run %.2f)" % [
		unlocks, float(gold_at_unlock_sum) / float(maxi(1, unlocks)), summons_total, float(summons_total) / float(seeds),
		purchases_total, float(purchases_total) / float(seeds), _spent_total, restock_total, spent_consumables_total, explore_total, float(explore_total) / float(seeds),
		mission_gold_total, float(mission_claims_total) / float(seeds)
	])
	print("final_gold_avg=%.1f final_level_avg=%.2f final_party_avg=%.2f starter_classes=%s" % [
		float(final_gold_total) / float(seeds), final_level_sum / float(seeds), final_party_sum / float(seeds), str(class_counts)
	])
	print("floor | reach | win% | rounds | hp_loss% | deaths | casts | abil | cons | bought | summons | party | restock | explore_gold | gold_pre | lvl")
	for floor_number in range(1, max_floors + 1):
		var index := floor_number - 1
		var count := maxi(1, attempts[index])
		print("%5d | %4d%% | %4d | %6.1f | %8.1f | %6.1f | %5.1f | %4.1f | %4.1f | %6.1f | %7.1f | %5.1f | %7.1f | %12.1f | %8.1f | %3.1f" % [
			floor_number,
			int(round(100.0 * float(attempts[index]) / float(seeds))),
			int(round(100.0 * float(wins[index]) / float(count))),
			float(rounds_sum[index]) / float(count),
			hp_loss_sum[index] / float(count),
			float(deaths_sum[index]) / float(count),
			float(casts_sum[index]) / float(count),
			float(abil_sum[index]) / float(count),
			float(cons_sum[index]) / float(count),
			float(bought_sum[index]) / float(count),
			float(summon_sum[index]) / float(count),
			party_size_sum[index] / float(count),
			float(restock_sum[index]) / float(count),
			float(explore_sum[index]) / float(count),
			float(gold_pre_sum[index]) / float(count),
			level_sum[index] / float(count)
		])
	print("completed_by_class=%s" % str(class_completed))
	return true

# Подбирает seed'ы новой игры: для каждого seed_offset — seed, при котором
# генератор даёт нужный класс (или просто SOLO_GAME_SEED_BASE + offset).
# Если подходящих seed'ов не хватает, возвращает пустой массив (ошибка
# вызывающего кода, а не подмена случайным классом).
func _class_seed_map(seeds: int, class_filter: String) -> Array:
	var result: Array = []
	if class_filter.is_empty():
		for seed_offset in range(seeds):
			result.append(SOLO_GAME_SEED_BASE + seed_offset)
		return result
	var config_loader = HeroGeneratorConfigLoader.new()
	var config: Dictionary = config_loader.load_config()
	if config.is_empty():
		return []
	var catalog_loader = RpgCatalogLoader.new()
	var catalogs: Dictionary = catalog_loader.load_all()
	if catalogs.is_empty():
		return []
	var generator = HeroGenerator.new()
	var matched: Array = []
	var candidate := SOLO_GAME_SEED_BASE
	var attempts := 0
	while matched.size() < seeds and attempts < 200000:
		attempts += 1
		candidate += 1
		var generated: Dictionary = generator.generate(candidate, catalogs, config)
		if not bool(generated.get("ok", false)):
			continue
		var hero: Dictionary = generated["hero"]
		var rpg: Dictionary = hero.get("rpg", {})
		if String(rpg.get("class_id", "")) == class_filter:
			matched.append(candidate)
	if matched.size() < seeds:
		return []
	return matched

# Призыв героев после открытия гильдии: одиночные призывы, пока есть золото
# на призыв и в отряде меньше 5 героев (новый герой сразу встаёт в отряд).
# Возвращает число выполненных призывов.
func _summon_until_party_full(session, seed_offset: int, summon_counter: int) -> int:
	var summoned := 0
	var steps := 0
	var price := _summon_price(session)
	if price <= 0:
		return 0
	# Этап N2: добираем активный отряд до 4 героев (MAX_PARTY_SIZE); далее призыв идёт в резерв.
	while steps < SOLO_MAX_SUMMON_STEPS and session.heroes.size() < 4 and int(session.gold) >= price:
		steps += 1
		var summon_seed := SOLO_SUMMON_SEED_BASE + seed_offset * 100 + summon_counter + steps - 1
		var result: Dictionary = session.summon_heroes("", false, summon_seed)
		if not bool(result.get("ok", false)):
			break
		summoned += 1
	return summoned

func _summon_price(session) -> int:
	var content: Dictionary = session.get_gacha_content()
	var raw_banners: Variant = content.get("banners", [])
	if typeof(raw_banners) == TYPE_ARRAY and not (raw_banners as Array).is_empty():
		var first: Variant = (raw_banners as Array)[0]
		if typeof(first) == TYPE_DICTIONARY:
			var cost_value: Variant = (first as Dictionary).get("cost_gold", 0)
			if typeof(cost_value) == TYPE_INT or typeof(cost_value) == TYPE_FLOAT:
				return maxi(0, int(cost_value))
	return 0

# Покупает по 1 настою самому «бедному» по настойкам герою, пока хватает золота
# и есть место в стеке (до 99). Возвращает число купленных настоев.
func _buy_potions(session) -> int:
	var bought := 0
	if _item_price <= 0:
		return 0
	var steps := 0
	while int(session.gold) >= _item_price and steps < MAX_PURCHASE_STEPS:
		steps += 1
		var best_index := -1
		var best_count := 2147483647
		for index in range(session.heroes.size()):
			var hero: Dictionary = session.heroes[index]
			var count := _potion_count(hero)
			if count < 0 or count >= MAX_ITEM_QUANTITY:
				continue
			if count < best_count:
				best_count = count
				best_index = index
		if best_index < 0:
			break
		var hero_id := String((session.heroes[best_index] as Dictionary).get("id", "")).strip_edges()
		if hero_id.is_empty():
			break
		var result: Dictionary = session.buy_item(hero_id, ITEM_ID, 1)
		if not bool(result.get("ok", false)):
			break
		_spent_total += int(result.get("total_cost", 0))
		bought += 1
	return bought

# Количество настоев у героя или -1, если у героя нет валидного rpg/инвентаря.
func _potion_count(hero: Dictionary) -> int:
	var raw_rpg: Variant = hero.get("rpg", null)
	if typeof(raw_rpg) != TYPE_DICTIONARY or (raw_rpg as Dictionary).is_empty():
		return -1
	var raw_inventory: Variant = (raw_rpg as Dictionary).get("inventory", null)
	if raw_inventory == null:
		return 0
	if typeof(raw_inventory) != TYPE_ARRAY:
		return -1
	for entry in (raw_inventory as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("item_id", "")).strip_edges() == ITEM_ID:
			return int((entry as Dictionary).get("quantity", 0))
	return 0

func _item_price_from_catalogs(catalogs: Dictionary) -> int:
	var raw_items: Variant = catalogs.get("items", [])
	if typeof(raw_items) != TYPE_ARRAY:
		return 0
	for entry in (raw_items as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")).strip_edges() == ITEM_ID:
			var raw_price: Variant = (entry as Dictionary).get("value_gp", 0)
			if typeof(raw_price) == TYPE_INT or typeof(raw_price) == TYPE_FLOAT:
				return maxi(0, int(raw_price))
	return 0

func _hp_loss_percent(party: Array) -> float:
	var max_total := 0
	var hp_total := 0
	for hero in party:
		if typeof(hero) != TYPE_DICTIONARY:
			continue
		var hero_dict: Dictionary = hero
		var max_hp := int(hero_dict.get("max_hp", 0))
		max_total += max_hp
		hp_total += clampi(int(hero_dict.get("hp", 0)), 0, maxi(0, max_hp))
	if max_total <= 0:
		return 0.0
	return 100.0 * float(max_total - hp_total) / float(max_total)
