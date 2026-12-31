extends SceneTree

## Офлайн-симулятор кампании с экономикой (runtime его не использует; при
## создании export_presets.cfg исключить tools/* и tests/* через exclude_filter).
## Запуск: Godot --headless --path . --script res://tools/campaign_sim.gd [-- --seeds=N --floors=N --no-buy --no-guild]
##
## В отличие от `tools/balance_sim.gd` (независимые этажи со свежим стартовым
## инвентарём и «идеальным» XP), моделирует последовательную кампанию через
## реальную `GameSession`: стартовая партия и 100 золота, бой на каждом этаже
## (`BattleManager` с реальными правилами/каталогами), затем
## `GameSession.apply_battle_result` (награды золота/XP, прогрессия и ASI,
## списание израсходованных расходников, пополнение раз в 3 этажа), при
## включённом `--no-guild=false` — «День в гильдии» после каждой победы
## (`simulate_guild_cycle`: проверка Выживания Лиры и награда золотом), перед
## боем — покупка настоев за золото по политике «самому бедному по настойкам
## герою» (пока хватает золота; `--no-buy` отключает). Поражение завершает
## прогон seed'а (hardcore-оценка первого прохождения без откатов).
## Сид боя: SEED_START + seed_offset * SEED_FLOOR_SPAN + floor_number
## (детерминированно; --floors ограничен SEED_FLOOR_SPAN - 1, чтобы не было
## коллизий между seed'ами и этажами).
## Раунды = вызовы advance(turn_interval); это ровно один раунд за вызов, пока
## turn_interval <= max_advance_delta и max_rounds_per_advance >= 1 (проверяется
## при запуске).
## Метрики: доля прогонов, дошедших до этажа N; побед на этаже с первой
## попытки; раунды, потери HP, гибели, касты/способности/расходники; покупки,
## траты, пополнения, награда разведки, золото и уровень на старте этажа.

const GameSession = preload("res://scripts/application/game_session.gd")
const BattleManager = preload("res://scripts/combat/battle_manager.gd")
const BattleRulesLoader = preload("res://scripts/infrastructure/battle_rules_loader.gd")
const MemorySaveRepository = preload("res://tools/memory_save_repository.gd")

const MAX_FLOORS := 12
const SEEDS := 20
const SEED_START := 1
const MAX_ROUNDS := 200
const ITEM_ID := "item_restoration_draught"
const MAX_ITEM_QUANTITY := 99
const MAX_PURCHASE_STEPS := 500
const SEED_FLOOR_SPAN := 1000

var _rules: Dictionary = {}
var _no_buy := false
var _no_guild := false
var _item_price := 0
var _spent_total := 0

func _init() -> void:
	var seeds := SEEDS
	var max_floors := MAX_FLOORS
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
	probe_session.load_or_create()
	if not _probe_ready(probe_session):
		printerr("campaign_sim: RPG catalogs or starting party with rpg/inventory unavailable")
		quit(1)
		return
	_item_price = _item_price_from_catalogs(probe_session.get_rpg_catalogs())
	if _item_price <= 0 and not _no_buy:
		printerr("campaign_sim: item %s price unavailable" % ITEM_ID)
		quit(1)
		return
	_run(seeds, max_floors)
	quit(0)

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

func _run(seeds: int, max_floors: int) -> void:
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
	for seed_offset in range(seeds):
		var session = GameSession.new("", MemorySaveRepository.new())
		session.load_or_create()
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
