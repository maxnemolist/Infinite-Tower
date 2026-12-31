extends RefCounted

signal log_message(message: String)
signal state_changed
signal battle_finished(victory: bool)

var party: Array[Dictionary] = []
var enemies: Array[Dictionary] = []
var paused := false
var active := false
var elapsed := 0.0
var turn_interval := 0.85
var focus_order := false
var finished := false

func setup(source_party: Array[Dictionary], floor_number: int) -> void:
	party = source_party
	enemies.clear()
	var enemy_count := mini(3 + int(floor_number / 3), 6)
	for i in range(enemy_count):
		var hp := 55 + floor_number * 12 + i * 8
		enemies.append({"id": "e%d" % i, "name": ["Пещерный зверь", "Теневой охотник", "Страж руин"][i % 3], "hp": hp, "max_hp": hp, "attack": 9 + floor_number * 2, "defense": 2 + floor_number})
	for hero in party:
		hero.alive = int(hero.hp) > 0

func start() -> void:
	active = true
	paused = false
	finished = false
	elapsed = 0.0
	log_message.emit("Отряд вступил в бой. Автоматические действия активированы.")

func advance(delta: float) -> void:
	if not active or paused or finished:
		return
	elapsed += delta
	while elapsed >= turn_interval:
		elapsed -= turn_interval
		_process_round()
		state_changed.emit()
		if _check_end():
			break

func _process_round() -> void:
	var living_enemies := _living(enemies)
	if living_enemies.is_empty():
		return
	for hero in party:
		if not hero.get("alive", true):
			continue
		living_enemies = _living(enemies)
		if living_enemies.is_empty():
			break
		var target: Dictionary = living_enemies[0] if focus_order else living_enemies.pick_random()
		var damage := maxi(1, int(hero.attack) - int(target.defense) + randi_range(-3, 3))
		target.hp = maxi(0, int(target.hp) - damage)
		log_message.emit("[color=#9ed8ff]%s[/color] наносит %d урона: %s." % [hero.name, damage, target.name])
		if target.hp == 0:
			log_message.emit("[color=#f6cf83]%s повержен.[/color]" % target.name)
			focus_order = false
	for enemy in enemies:
		if int(enemy.hp) <= 0:
			continue
		var targets := _living(party)
		if targets.is_empty():
			break
		var target: Dictionary = targets.pick_random()
		var damage := maxi(1, int(enemy.attack) - int(target.defense) + randi_range(-2, 2))
		target.hp = maxi(0, int(target.hp) - damage)
		if target.hp == 0:
			target.alive = false
			log_message.emit("[color=#ff9d9d]%s выведен из строя![/color]" % target.name)
		else:
			log_message.emit("%s атакует %s: %d урона." % [enemy.name, target.name, damage])

func issue_focus_order() -> void:
	focus_order = true
	log_message.emit("[color=#7ed8e8]Приказ: сосредоточить атаки на первой доступной цели![/color]")

func _living(units: Array[Dictionary]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for unit in units:
		if int(unit.hp) > 0 and unit.get("alive", true):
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
