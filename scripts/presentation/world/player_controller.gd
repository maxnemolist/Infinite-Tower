extends RefCounted
## PlayerController — тонкий адаптер между вводом, доменом Exploration и сценой мира
## (этап 2A; docs/WORLD_EXPLORATION.md). Слой: Presentation.
## Ввод (InputAdapter.world_axis / команда действия) → MoveIntent → ExplorationService.step →
## синхронизация CharacterBody2D/AnimatedSprite2D/камеры через WorldScene.
## Источник истины позиции — домен; физика тела используется только как представление.

signal room_changed(room_model: Dictionary, spawn_id: String)
signal interaction_completed(result: Dictionary)

var service = null
var body: Node = null
var input_adapter = null
var scene = null
var _last_room_ref := ""

func setup(exploration_service, player_body: Node, adapter, world_scene) -> void:
	service = exploration_service
	body = player_body
	input_adapter = adapter
	scene = world_scene
	_last_room_ref = String(service.current_room_ref()) if service != null else ""

## Один кадр: читает ось ввода, шагает домен, синхронизирует сцену и переходы.
func update(delta: float) -> Dictionary:
	if service == null:
		return {}
	var axis := Vector2.ZERO
	if input_adapter != null:
		axis = input_adapter.world_axis()
	var intent := {"dx": axis.x, "dy": axis.y, "dt": delta}
	var result: Dictionary = service.step(intent)
	if not bool(result.get("ok", false)):
		return result
	var transition: Variant = result.get("transition", {})
	if typeof(transition) == TYPE_DICTIONARY and not (transition as Dictionary).is_empty() and bool((transition as Dictionary).get("ok", false)):
		var new_room_ref := String(service.current_room_ref())
		if new_room_ref != _last_room_ref:
			_last_room_ref = new_room_ref
			room_changed.emit(service.current_room_model(), String((transition as Dictionary).get("spawn_id", "")))
		_sync_scene(service.position(), false)
	else:
		_sync_scene(service.position(), bool(result.get("moved", false)))
	return result

## Запрос действия (E / кнопка действия): домен выбирает ближайший объект/NPC.
func request_action() -> Dictionary:
	if service == null:
		return {}
	var result: Dictionary = service.interact()
	interaction_completed.emit(result)
	return result

func current_position() -> Vector2:
	return service.position() if service != null else Vector2.ZERO

func _sync_scene(new_position: Vector2, moving: bool) -> void:
	if body != null and is_instance_valid(body):
		body.position = new_position
	if scene != null and is_instance_valid(scene):
		scene.set_player_state(new_position, moving, service.facing())
