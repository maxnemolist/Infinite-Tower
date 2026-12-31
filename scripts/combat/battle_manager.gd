extends RefCounted

signal battle_event(event: Dictionary)
signal state_changed
signal battle_finished(victory: bool)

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
var turn_interval := 0.85
var focus_order := false
var finished := false
var rng := RandomNumberGenerator.new()

func _init(seed_value: int = 0) -> void:
	if seed_value != 0:
		rng.seed = seed_value
	else:
		rng.randomize()

func setup(source_party: Array[Dictionary], source_floor: int) -> void:
	_reset_state()
	floor_number = maxi(1, source_floor)
	party.clear()
	for source_hero in source_party:
		party.append(source_hero.duplicate(true))
	enemies.clear()
	var enemy_count := mini(3 + int(floor_number / 3), 6)
	for i in range(enemy_count):
		var hp := ENEMY_BASE_HP + floor_number * ENEMY_HP_PER_FLOOR + i * ENEMY_HP_PER_INDEX
		enemies.append({
			"id": "e%d" % i,
			"name": ENEMY_NAMES[i % ENEMY_NAMES.size()],
			"hp": hp,
			"max_hp": hp,
			"attack": ENEMY_BASE_ATTACK + floor_number * ENEMY_ATTACK_PER_FLOOR,
			"defense": ENEMY_BASE_DEFENSE + floor_number * ENEMY_DEFENSE_PER_FLOOR
		})
	for hero in party:
		hero["alive"] = int(hero.get("hp", 0)) > 0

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
	elapsed += clampf(delta, 0.0, MAX_ADVANCE_DELTA)
	var rounds := 0
	while elapsed >= turn_interval and rounds < MAX_ROUNDS_PER_ADVANCE:
		elapsed -= turn_interval
		rounds += 1
		_process_round()
		state_changed.emit()
		if _check_end():
			break
	if rounds >= MAX_ROUNDS_PER_ADVANCE and elapsed >= turn_interval:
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
		var target: Dictionary = living_enemies[0] if focus_order else _pick_random_unit(living_enemies)
		var damage := maxi(1, int(hero.attack) - int(target.defense) + rng.randi_range(-HERO_DAMAGE_SPREAD, HERO_DAMAGE_SPREAD))
		target.hp = maxi(0, int(target.hp) - damage)
		battle_event.emit({
			"type": "hero_attack",
			"actor": String(hero.name),
			"target": String(target.name),
			"damage": damage,
			"target_hp": int(target.hp)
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
		var damage := maxi(1, int(enemy.attack) - int(target.defense) + rng.randi_range(-ENEMY_DAMAGE_SPREAD, ENEMY_DAMAGE_SPREAD))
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
