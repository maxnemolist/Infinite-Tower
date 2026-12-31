extends RefCounted

const CharacterDecisionService = preload("res://scripts/domain/character/character_decision_service.gd")

signal battle_event(event: Dictionary)
signal state_changed
signal battle_finished(victory: bool)

const DEFAULT_TURN_INTERVAL := 0.85
const MAX_ADVANCE_DELTA := 1.0
const MAX_ROUNDS_PER_ADVANCE := 4
const HERO_DAMAGE_SPREAD := 3
const ENEMY_DAMAGE_SPREAD := 2
const ENEMY_BASE_HP := 55
const ENEMY_HP_PER_FLOOR := 12
const ENEMY_HP_PER_INDEX := 8
const ENEMY_BASE_ATTACK := 9
const ENEMY_ATTACK_PER_FLOOR := 2
const ENEMY_BASE_DEFENSE := 2
const ENEMY_DEFENSE_PER_FLOOR := 1
const ENEMY_NAMES := ["Пещерный зверь", "Теневой охотник", "Страж руин"]

var party: Array[Dictionary] = []
var enemies: Array[Dictionary] = []
var floor_number := 1
var paused := false
var active := false
var elapsed := 0.0
var turn_interval := DEFAULT_TURN_INTERVAL
var max_advance_delta := MAX_ADVANCE_DELTA
var max_rounds_per_advance := MAX_ROUNDS_PER_ADVANCE
var hero_damage_spread := HERO_DAMAGE_SPREAD
var enemy_damage_spread := ENEMY_DAMAGE_SPREAD
var focus_order := false
var finished := false
var rng := RandomNumberGenerator.new()
var rules: Dictionary = {}
var decision_service := CharacterDecisionService.new()

func _init(seed_value: int = 0) -> void:
	if seed_value != 0:
		rng.seed = seed_value
	else:
		rng.randomize()

func setup(source_party: Array[Dictionary], source_floor: int, source_rules: Dictionary = {}) -> void:
	_reset_state()
	floor_number = maxi(1, source_floor)
	_apply_rules(source_rules)
	party.clear()
	for source_hero in source_party:
		party.append(source_hero.duplicate(true))
	enemies.clear()
	var count_base := _rule_int("enemy_count_base", 3)
	var count_divisor := maxi(1, _rule_int("enemy_count_floor_divisor", 3))
	var count_max := maxi(1, _rule_int("enemy_count_max", 6))
	var hp_base := _rule_int("enemy_hp_base", ENEMY_BASE_HP)
	var hp_per_floor := _rule_int("enemy_hp_per_floor", ENEMY_HP_PER_FLOOR)
	var hp_per_index := _rule_int("enemy_hp_per_index", ENEMY_HP_PER_INDEX)
	var attack_base := _rule_int("enemy_attack_base", ENEMY_BASE_ATTACK)
	var attack_per_floor := _rule_int("enemy_attack_per_floor", ENEMY_ATTACK_PER_FLOOR)
	var defense_base := _rule_int("enemy_defense_base", ENEMY_BASE_DEFENSE)
	var defense_per_floor := _rule_int("enemy_defense_per_floor", ENEMY_DEFENSE_PER_FLOOR)
	var enemy_names := _rule_names()
	var enemy_count := mini(count_base + int(floor_number / count_divisor), count_max)
	for i in range(enemy_count):
		var hp := hp_base + floor_number * hp_per_floor + i * hp_per_index
		enemies.append({
			"id": "e%d" % i,
			"name": enemy_names[i % enemy_names.size()],
			"hp": hp,
			"max_hp": hp,
			"attack": attack_base + floor_number * attack_per_floor,
			"defense": defense_base + floor_number * defense_per_floor
		})
	for hero in party:
		hero["alive"] = int(hero.get("hp", 0)) > 0

func _apply_rules(source_rules: Dictionary) -> void:
	rules = source_rules.duplicate(true) if not source_rules.is_empty() else {}
	turn_interval = _rule_float("turn_interval", DEFAULT_TURN_INTERVAL)
	max_advance_delta = _rule_float("max_advance_delta", MAX_ADVANCE_DELTA)
	max_rounds_per_advance = _rule_int("max_rounds_per_advance", MAX_ROUNDS_PER_ADVANCE)
	hero_damage_spread = _rule_int("hero_damage_spread", HERO_DAMAGE_SPREAD)
	enemy_damage_spread = _rule_int("enemy_damage_spread", ENEMY_DAMAGE_SPREAD)

func _rule_float(key: String, default_value: float) -> float:
	if rules.has(key) and (typeof(rules[key]) == TYPE_INT or typeof(rules[key]) == TYPE_FLOAT):
		return float(rules[key])
	return default_value

func _rule_int(key: String, default_value: int) -> int:
	if rules.has(key) and (typeof(rules[key]) == TYPE_INT or typeof(rules[key]) == TYPE_FLOAT):
		return int(rules[key])
	return default_value

func _rule_names() -> Array[String]:
	var result: Array[String] = []
	var value: Variant = rules.get("enemy_names", null)
	if typeof(value) == TYPE_ARRAY and not (value as Array).is_empty():
		for entry in value:
			result.append(String(entry))
		return result
	for entry in ENEMY_NAMES:
		result.append(String(entry))
	return result

func start() -> void:
	active = true
	paused = false
	finished = false
	elapsed = 0.0
	focus_order = false
	battle_event.emit({"type": "battle_started", "floor": floor_number})

func advance(delta: float) -> void:
	if not active or paused or finished:
		return
	elapsed += clampf(delta, 0.0, max_advance_delta)
	var rounds := 0
	while elapsed >= turn_interval and rounds < max_rounds_per_advance:
		elapsed -= turn_interval
		rounds += 1
		_process_round()
		state_changed.emit()
		if _check_end():
			break
	if rounds >= max_rounds_per_advance and elapsed >= turn_interval:
		elapsed = fmod(elapsed, turn_interval)

func _reset_state() -> void:
	active = false
	paused = false
	finished = false
	elapsed = 0.0
	focus_order = false

func _process_round() -> void:
	var living_enemies := _living(enemies)
	if living_enemies.is_empty():
		return
	for hero in party:
		if not bool(hero.get("alive", true)):
			continue
		living_enemies = _living(enemies)
		if living_enemies.is_empty():
			break
		var decision: Dictionary = decision_service.choose_attack_target(hero, party, enemies, {"focus_order": focus_order})
		var target: Dictionary = _find_living_enemy_by_id(enemies, String(decision.get("target_id", "")))
		if target.is_empty():
			target = living_enemies[0]
		var damage := maxi(1, int(hero.attack) - int(target.defense) + rng.randi_range(-hero_damage_spread, hero_damage_spread))
		target.hp = maxi(0, int(target.hp) - damage)
		battle_event.emit({
			"type": "hero_attack",
			"actor": String(hero.name),
			"target": String(target.name),
			"target_id": String(target.get("id", "")),
			"damage": damage,
			"target_hp": int(target.hp),
			"decision_reason": String(decision.get("reason", "")),
			"decision_score": float(decision.get("score", 0.0))
		})
		if int(target.hp) == 0:
			battle_event.emit({"type": "enemy_defeated", "target": String(target.name)})
	for enemy in enemies:
		if int(enemy.hp) <= 0:
			continue
		var targets := _living(party)
		if targets.is_empty():
			break
		var target: Dictionary = _pick_random_unit(targets)
		var damage := maxi(1, int(enemy.attack) - int(target.defense) + rng.randi_range(-enemy_damage_spread, enemy_damage_spread))
		target.hp = maxi(0, int(target.hp) - damage)
		if int(target.hp) == 0:
			target.alive = false
			battle_event.emit({
				"type": "hero_defeated",
				"actor": String(enemy.name),
				"target": String(target.name),
				"damage": damage
			})
		else:
			battle_event.emit({
				"type": "enemy_attack",
				"actor": String(enemy.name),
				"target": String(target.name),
				"damage": damage,
				"target_hp": int(target.hp)
			})

func issue_focus_order() -> void:
	focus_order = true
	battle_event.emit({"type": "focus_order"})

func _pick_random_unit(units: Array[Dictionary]) -> Dictionary:
	return units[rng.randi_range(0, units.size() - 1)]

func _find_living_enemy_by_id(enemies: Array[Dictionary], enemy_id: String) -> Dictionary:
	for enemy in enemies:
		if String(enemy.get("id", "")) == enemy_id and int(enemy.get("hp", 0)) > 0 and bool(enemy.get("alive", true)):
			return enemy
	return {}

func _living(units: Array[Dictionary]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for unit in units:
		if int(unit.hp) > 0 and bool(unit.get("alive", true)):
			result.append(unit)
	return result

func _check_end() -> bool:
	if _living(enemies).is_empty():
		active = false
		finished = true
		battle_finished.emit(true)
		return true
	if _living(party).is_empty():
		active = false
		finished = true
		battle_finished.emit(false)
		return true
	return false
