extends SceneTree

## Офлайн-симулятор баланса (не входит в runtime/export).
## Запуск: Godot --headless --path . --script res://tools/balance_sim.gd [-- --solo --class=<id>]
##
## Режим по умолчанию (групповой, история): прогоняет реальные правила
## `data/battle_rules.json`, стартовых героев `data/heroes.json` и RPG-каталоги
## `data/rpg/*` через `BattleManager` для этажей 1..MAX_FLOORS на нескольких
## seed. Перед этажом N героям начисляется суммарный XP за победы на этажах
## 1..N-1 (реальная прогрессия `RpgProgressionService.apply_xp`).
##
## Режим `--solo` (одиночный старт): для каждого класса из `class_ids` конфигурации (20: 5 базовых + 15 хоумбрю)
## генерируется случайный стартовый герой (`HeroGenerator`, seed инъектируется)
## и прогоняются сольные этажи 1..solo_floor_limit на seed'ах: победы, раунды,
## потери HP, гибели, заклинания/способности/расходники, средний уровень.
## XP начисляется как в кампании (за победы на предыдущих этажах).
##
## Необязательные аргументы после `--`:
##   --seeds=N           число seed на этаж (20);
##   --floors=N          максимальный этаж (12; в --solo по умолчанию рубеж сольных этажей);
##   --no-consumables    обнулить `rpg.inventory` у героев;
##   --solo              одиночный старт (по классам);
##   --class=<class_id>  в --solo ограничить одним классом (class_warrior и т.п.).
## Модель упрощена: каждый этаж — независимые прогоны seed'ов с полным HP и
## СТАРТОВЫМ инвентарём героев; `life` героев не эволюционирует.

const BattleRulesLoader = preload("res://scripts/infrastructure/battle_rules_loader.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const HeroGenerator = preload("res://scripts/domain/heroes/hero_generator.gd")
const HeroGeneratorConfigLoader = preload("res://scripts/infrastructure/hero_generator_config_loader.gd")
const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const RpgProgressionService = preload("res://scripts/domain/rpg/rpg_progression_service.gd")
const BattleManager = preload("res://scripts/combat/battle_manager.gd")

const MAX_FLOORS := 12
const SEED_START := 1
const SEEDS := 20
const MAX_ROUNDS := 200

func _init() -> void:
	var seeds := SEEDS
	var max_floors := MAX_FLOORS
	var floors_explicit := false
	var no_consumables := false
	var solo_mode := false
	var class_filter := ""
	for argument in OS.get_cmdline_user_args():
		var text := String(argument)
		if text.begins_with("--seeds="):
			seeds = maxi(1, int(text.substr(8)))
		elif text.begins_with("--floors="):
			max_floors = maxi(1, int(text.substr(9)))
			floors_explicit = true
		elif text == "--no-consumables":
			no_consumables = true
		elif text == "--solo":
			solo_mode = true
		elif text.begins_with("--class="):
			class_filter = text.substr(8).strip_edges()
	var rules_loader = BattleRulesLoader.new()
	var rules: Dictionary = rules_loader.load_rules()
	if rules.is_empty():
		printerr("balance_sim: rules load failed: %s" % rules_loader.last_error)
		quit(1)
		return
	var catalog_loader = RpgCatalogLoader.new()
	var catalogs: Dictionary = catalog_loader.load_all()
	if catalogs.is_empty():
		printerr("balance_sim: rpg catalogs load failed: %s" % catalog_loader.last_error)
		quit(1)
		return
	if solo_mode:
		var solo_limit := maxi(1, int(rules.get("solo_floor_limit", 5)))
		if not floors_explicit:
			max_floors = solo_limit
		var solo_ok: bool = _run_solo(seeds, max_floors, no_consumables, class_filter, rules, catalogs)
		quit(0 if solo_ok else 1)
		return
	var hero_loader = HeroContentLoader.new()
	var base_heroes: Array[Dictionary] = hero_loader.load_starting_party()
	if base_heroes.is_empty():
		printerr("balance_sim: heroes load failed: %s" % hero_loader.last_error)
		quit(1)
		return
	# Этап N2: активный отряд — 4 героя (лимит 5→4).
	var party: Array[Dictionary] = []
	for index in range(mini(base_heroes.size(), 4)):
		party.append(base_heroes[index])
	_run_group(seeds, max_floors, no_consumables, rules, catalogs, party)
	quit(0)

func _xp_reward_for_floor(rules: Dictionary, floor_number: int) -> int:
	var reward := int(rules.get("reward_base_xp", 0)) + int(rules.get("reward_xp_per_floor", 0)) * floor_number
	var solo_limit := int(rules.get("solo_floor_limit", 0))
	if solo_limit > 0 and floor_number >= 1 and floor_number <= solo_limit:
		reward += int(rules.get("solo_reward_xp_bonus", 0))
	return maxi(0, reward)

func _run_group(seeds: int, max_floors: int, no_consumables: bool, rules: Dictionary, catalogs: Dictionary, base_heroes: Array[Dictionary]) -> void:
	var progression = RpgProgressionService.new()
	var turn_interval := float(rules.get("turn_interval", 0.85))
	print("mode=group seeds=%d floors=%d no_consumables=%s" % [seeds, max_floors, str(no_consumables)])
	print("floor | lvl | enemies | win% | rounds | hp_loss% | deaths | casts | abil | cons")
	var total_xp := 0
	for floor_number in range(1, max_floors + 1):
		if floor_number > 1:
			total_xp += _xp_reward_for_floor(rules, floor_number - 1)
		var stats := _simulate_floor(base_heroes, floor_number, seeds, MAX_ROUNDS, rules, catalogs, progression, total_xp, no_consumables, func(seed_offset: int) -> int:
			return SEED_START + seed_offset
		)
		print("%5d | %3.1f | %7.1f | %4d | %6.1f | %8.1f | %6.1f | %5.1f | %4.1f | %4.1f" % [
			floor_number,
			float(stats["level_sum"]) / float(seeds * maxi(1, base_heroes.size())),
			float(stats["enemies"]) / float(seeds),
			int(round(100.0 * float(stats["wins"]) / float(seeds))),
			float(stats["rounds"]) / float(seeds),
			float(stats["hp_loss"]) / float(seeds),
			float(stats["deaths"]) / float(seeds),
			float(stats["casts"]) / float(seeds),
			float(stats["abilities"]) / float(seeds),
			float(stats["consumables"]) / float(seeds)
		])

# --- Одиночный старт по классам ---------------------------------------------

func _run_solo(seeds: int, max_floors: int, no_consumables: bool, class_filter: String, rules: Dictionary, catalogs: Dictionary) -> bool:
	var config_loader = HeroGeneratorConfigLoader.new()
	var config: Dictionary = config_loader.load_config()
	if config.is_empty():
		printerr("balance_sim: generator config load failed: %s" % config_loader.last_error)
		return false
	var generator = HeroGenerator.new()
	var progression = RpgProgressionService.new()
	var turn_interval := float(rules.get("turn_interval", 0.85))
	var class_ids: Array = config["class_ids"]
	if not class_filter.is_empty():
		if not class_ids.has(class_filter):
			printerr("balance_sim: unknown class %s" % class_filter)
			return false
		class_ids = [class_filter]
	print("mode=solo seeds=%d floors=%d no_consumables=%s classes=%s" % [seeds, max_floors, str(no_consumables), ",".join(PackedStringArray(class_ids))])
	print("class | floor | lvl | enemies | win% | rounds | hp_loss% | deaths | casts | abil | cons")
	var all_ok := true
	for class_index in range(class_ids.size()):
		var class_id := String(class_ids[class_index])
		var class_wins_total := 0
		var class_attempts_total := 0
		for floor_number in range(1, max_floors + 1):
			var total_xp := 0
			for won_floor in range(1, floor_number):
				total_xp += _xp_reward_for_floor(rules, won_floor)
			var generated_starter: Dictionary = generator.generate(50000 + class_index * 1000, catalogs, config, {"class_id": class_id})
			if not bool(generated_starter.get("ok", false)):
				printerr("balance_sim: generation failed for %s: %s" % [class_id, String(generated_starter.get("error", ""))])
				return false
			var base_party: Array[Dictionary] = [generated_starter["hero"]]
			var stats := _simulate_floor(base_party, floor_number, seeds, MAX_ROUNDS, rules, catalogs, progression, total_xp, no_consumables, func(seed_offset: int) -> int:
				return 700000 + class_index * 100000 + seed_offset * 100 + floor_number
			)
			var win_percent := int(round(100.0 * float(stats["wins"]) / float(seeds)))
			class_wins_total += int(stats["wins"])
			class_attempts_total += seeds
			if win_percent < 70:
				all_ok = false
			print("%-14s | %5d | %3.1f | %7.1f | %4d | %6.1f | %8.1f | %6.1f | %5.1f | %4.1f | %4.1f" % [
				class_id,
				floor_number,
				float(stats["level_sum"]) / float(seeds),
				float(stats["enemies"]) / float(seeds),
				win_percent,
				float(stats["rounds"]) / float(seeds),
				float(stats["hp_loss"]) / float(seeds),
				float(stats["deaths"]) / float(seeds),
				float(stats["casts"]) / float(seeds),
				float(stats["abilities"]) / float(seeds),
				float(stats["consumables"]) / float(seeds)
			])
		print("%-14s | TOTAL |     |         | %4d |        |          |        |       |      |" % [class_id, int(round(100.0 * float(class_wins_total) / float(maxi(1, class_attempts_total))))])
	print("solo_all_classes_win_ge_70=%s" % str(all_ok))
	return true

func _simulate_floor(base_party: Array[Dictionary], floor_number: int, seeds: int, max_rounds: int, rules: Dictionary, catalogs: Dictionary, progression, total_xp: int, no_consumables: bool, seed_for: Callable) -> Dictionary:
	var turn_interval := float(rules.get("turn_interval", 0.85))
	var wins := 0
	var rounds_sum := 0
	var hp_loss_sum := 0.0
	var deaths_sum := 0
	var casts_sum := 0
	var abil_sum := 0
	var cons_sum := 0
	var level_sum := 0
	var enemy_sum := 0
	for seed_offset in range(seeds):
		var party := _party_at_xp(base_party, total_xp, progression, catalogs, no_consumables)
		var battle = BattleManager.new(int(seed_for.call(seed_offset)))
		var counts: Dictionary = {"spell_cast": 0, "ability_used": 0, "consumable_used": 0, "hero_defeated": 0}
		battle.battle_event.connect(func(event: Dictionary) -> void:
			var event_type := String(event.get("type", ""))
			if counts.has(event_type):
				counts[event_type] = int(counts[event_type]) + 1
		)
		var outcome: Dictionary = {"victory": false}
		battle.battle_finished.connect(func(victory: bool) -> void:
			outcome["victory"] = victory
		)
		battle.setup(party, floor_number, rules, catalogs)
		battle.start()
		var rounds := 0
		while not bool(battle.finished) and rounds < max_rounds:
			battle.advance(turn_interval)
			rounds += 1
		if bool(battle.finished) and bool(outcome["victory"]):
			wins += 1
		rounds_sum += rounds
		hp_loss_sum += _hp_loss_percent(battle.party)
		deaths_sum += int(counts["hero_defeated"])
		casts_sum += int(counts["spell_cast"])
		abil_sum += int(counts["ability_used"])
		cons_sum += int(counts["consumable_used"])
		enemy_sum += battle.enemies.size()
		for hero in battle.party:
			level_sum += int(hero.get("level", 1))
	return {
		"wins": wins,
		"rounds": rounds_sum,
		"hp_loss": hp_loss_sum,
		"deaths": deaths_sum,
		"casts": casts_sum,
		"abilities": abil_sum,
		"consumables": cons_sum,
		"level_sum": level_sum,
		"enemies": enemy_sum
	}

func _party_at_xp(base_heroes: Array[Dictionary], total_xp: int, progression, catalogs: Dictionary, no_consumables: bool = false) -> Array[Dictionary]:
	var party: Array[Dictionary] = []
	for hero in base_heroes:
		var copy: Dictionary = hero.duplicate(true)
		if total_xp > 0:
			progression.apply_xp(copy, total_xp, catalogs)
		if no_consumables and typeof(copy.get("rpg", null)) == TYPE_DICTIONARY:
			(copy["rpg"] as Dictionary)["inventory"] = []
		party.append(copy)
	return party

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
