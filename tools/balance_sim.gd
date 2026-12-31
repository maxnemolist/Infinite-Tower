extends SceneTree

## Офлайн-симулятор баланса (не входит в runtime/export).
## Запуск: Godot --headless --path . --script res://tools/balance_sim.gd
##
## Прогоняет реальные правила `data/battle_rules.json`, стартовых героев
## `data/heroes.json` и RPG-каталоги `data/rpg/*` через `BattleManager` для
## этажей 1..MAX_FLOORS на нескольких seed. Перед этажом N героям начисляется
## суммарный XP за победы на этажах 1..N-1 (реальная прогрессия
## `RpgProgressionService.apply_xp`), чтобы отразить рост уровня/способностей/
## ячеек. Для каждого этажа печатается сводка: доля побед, средние раунды,
## потери HP отряда, гибели героев, использования заклинаний/способностей/
## расходников.
##
## Модель упрощена: каждый этаж — независимые прогоны seed'ов с полным HP
## отряда и СТАРТОВЫМ инвентарём героев (списание расходников и пополнение раз
## в 3 этажа между этажами не моделируются; `--no-consumables` обнуляет
## инвентарь для консервативной оценки); `life` героев не эволюционирует.

const BattleRulesLoader = preload("res://scripts/infrastructure/battle_rules_loader.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const RpgProgressionService = preload("res://scripts/domain/rpg/rpg_progression_service.gd")
const BattleManager = preload("res://scripts/combat/battle_manager.gd")

const MAX_FLOORS := 12
const SEED_START := 1
const SEEDS := 20
const MAX_ROUNDS := 200

## Необязательные аргументы после `--` (в скобках значения по умолчанию):
##   --seeds=N           число seed на этаж (20);
##   --floors=N          максимальный этаж (12);
##   --no-consumables    обнулить `rpg.inventory` у героев (консервативная оценка без расходников).
## Инвентарь героев на каждом этаже — стартовый (из data/heroes.json): списание
## расходников и пополнение раз в 3 этажа между этажами не моделируются; `life`
## героев не эволюционирует; XP начисляется как при победах на всех этажах 1..N-1.
func _init() -> void:
	var seeds := SEEDS
	var max_floors := MAX_FLOORS
	var no_consumables := false
	for argument in OS.get_cmdline_user_args():
		var text := String(argument)
		if text.begins_with("--seeds="):
			seeds = maxi(1, int(text.substr(8)))
		elif text.begins_with("--floors="):
			max_floors = maxi(1, int(text.substr(9)))
		elif text == "--no-consumables":
			no_consumables = true
	var rules_loader = BattleRulesLoader.new()
	var rules: Dictionary = rules_loader.load_rules()
	if rules.is_empty():
		printerr("balance_sim: rules load failed: %s" % rules_loader.last_error)
		quit(1)
		return
	var hero_loader = HeroContentLoader.new()
	var base_heroes: Array[Dictionary] = hero_loader.load_starting_party()
	if base_heroes.is_empty():
		printerr("balance_sim: heroes load failed: %s" % hero_loader.last_error)
		quit(1)
		return
	var catalog_loader = RpgCatalogLoader.new()
	var catalogs: Dictionary = catalog_loader.load_all()
	if catalogs.is_empty():
		printerr("balance_sim: rpg catalogs load failed: %s" % catalog_loader.last_error)
		quit(1)
		return
	var progression = RpgProgressionService.new()
	var xp_base := int(rules.get("reward_base_xp", 0))
	var xp_floor := int(rules.get("reward_xp_per_floor", 0))
	var turn_interval := float(rules.get("turn_interval", 0.85))
	print("seeds=%d floors=%d no_consumables=%s" % [seeds, max_floors, str(no_consumables)])
	print("floor | lvl | enemies | win% | rounds | hp_loss% | deaths | casts | abil | cons")
	var total_xp := 0
	for floor_number in range(1, max_floors + 1):
		if floor_number > 1:
			# XP за победу на предыдущем этаже (начисляется каждому герою).
			total_xp += xp_base + xp_floor * (floor_number - 1)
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
			var party := _party_at_xp(base_heroes, total_xp, progression, catalogs, no_consumables)
			var battle = BattleManager.new(SEED_START + seed_offset)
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
			while not bool(battle.finished) and rounds < MAX_ROUNDS:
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
		var mean_level := float(level_sum) / float(seeds * maxi(1, base_heroes.size()))
		print("%5d | %3.1f | %7.1f | %4d | %6.1f | %8.1f | %6.1f | %5.1f | %4.1f | %4.1f" % [
			floor_number,
			mean_level,
			float(enemy_sum) / float(seeds),
			int(round(100.0 * float(wins) / float(seeds))),
			float(rounds_sum) / float(seeds),
			hp_loss_sum / float(seeds),
			float(deaths_sum) / float(seeds),
			float(casts_sum) / float(seeds),
			float(abil_sum) / float(seeds),
			float(cons_sum) / float(seeds)
		])
	quit(0)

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
