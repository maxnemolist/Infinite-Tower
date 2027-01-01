extends SceneTree
## Этап N1: тесты чистой навигации ExpeditionNavigation (сетка 8 px, коллайдер
## 12×10, детерминированный BFS по 4 направлениям, waypoint-пути, запретные зоны).

const Nav = preload("res://scripts/domain/exploration/expedition_navigation.gd")
const ContentRegistry = preload("res://scripts/infrastructure/content/content_registry.gd")
const FloorContentAdapter = preload("res://scripts/infrastructure/content/floor_content_adapter.gd")

var _passed := 0
var _failed := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	_test_grid_and_walkability()
	_test_pathfinding_synthetic()
	_test_blocked_rects()
	_test_floor_001_rooms()
	print("\nExpedition navigation tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _synthetic_room(cols: int = 20, rows: int = 15) -> Dictionary:
	return {
		"id": "test_room",
		"ref": "floors/test/rooms/test_room",
		"bounds_px": Rect2(0.0, 0.0, float(cols * 16), float(rows * 16)),
		"solids": [],
		"objects": [],
		"npcs": [],
		"exits": [],
		"triggers": [],
	}

func _load_model(floor_id: String) -> Dictionary:
	var registry = ContentRegistry.new()
	var adapter = FloorContentAdapter.new()
	adapter.register(registry)
	if not registry.load_manifest():
		return {}
	var result: Dictionary = adapter.load_floor(registry, floor_id)
	return result.get("model", {}) if bool(result.get("ok", false)) else {}

func _waypoints_walkable(bounds: Rect2, solids: Array, path: Array, blocked: Array = []) -> bool:
	for raw in path:
		if typeof(raw) != TYPE_VECTOR2:
			return false
		if not Nav.is_position_walkable(bounds, solids, raw as Vector2, blocked):
			return false
	return true

func _test_grid_and_walkability() -> void:
	var room := _synthetic_room(20, 15)
	var grid: Dictionary = Nav.build_grid(room)
	_check(Nav.grid_ready(grid), "grid: synthetic room grid ready")
	_check(int(grid.get("cols", 0)) == 41 and int(grid.get("rows", 0)) == 31, "grid: 320x240 -> 41x31 cells (%dx%d)" % [int(grid.get("cols", 0)), int(grid.get("rows", 0))])
	_check(Nav.is_cell_walkable(grid, Vector2i(20, 15)), "grid: center cell walkable")
	_check(not Nav.is_cell_walkable(grid, Vector2i(0, 15)), "grid: edge cell not walkable (collider exceeds bounds)")
	_check(not Nav.is_cell_walkable(grid, Vector2i(-1, 15)) and not Nav.is_cell_walkable(grid, Vector2i(41, 15)), "grid: out-of-range cells safe")
	var bounds := room["bounds_px"] as Rect2
	_check(Nav.is_position_walkable(bounds, [], Vector2(100, 100)), "walkable: free position accepted")
	_check(not Nav.is_position_walkable(bounds, [], Vector2(4, 100)), "walkable: too close to left bound rejected")
	_check(not Nav.is_position_walkable(bounds, [], Vector2(100, 5)), "walkable: too close to top bound rejected (collider height 10)")
	_check(Nav.is_position_walkable(bounds, [Rect2(0, 0, 16, 16)], Vector2(100, 100)), "walkable: solid far away ignored")
	_check(not Nav.is_position_walkable(bounds, [Rect2(96, 96, 16, 16)], Vector2(100, 100)), "walkable: position inside solid rejected")
	_check(not Nav.is_position_walkable(bounds, [], Vector2(100, 100), [Rect2(92, 92, 32, 32)]), "walkable: blocked rect rejected")
	# Детерминированный выбор ближайшей клетки при равных расстояниях.
	var first_choice := Nav.nearest_walkable_cell(grid, Vector2(100, 100))
	var second_choice := Nav.nearest_walkable_cell(grid, Vector2(100, 100))
	_check(first_choice == second_choice and first_choice == Vector2i(12, 12), "grid: nearest walkable cell deterministic tie-break (%s)" % str(first_choice))
	# Детерминизм build_grid.
	var grid_again: Dictionary = Nav.build_grid(room)
	_check((grid.get("cells", PackedByteArray()) as PackedByteArray) == (grid_again.get("cells", PackedByteArray()) as PackedByteArray), "grid: build_grid deterministic")

func _test_pathfinding_synthetic() -> void:
	var room := _synthetic_room(20, 15)
	var bounds := room["bounds_px"] as Rect2
	# Свободная комната: прямой путь по оси.
	var straight: Array = Nav.find_path_to_point(room, Vector2(80, 80), Vector2(200, 80), 36.0)
	_check(not straight.is_empty(), "path: straight path exists")
	_check(_waypoints_walkable(bounds, [], straight), "path: straight waypoints walkable")
	_check(straight[straight.size() - 1].distance_to(Vector2(200, 80)) <= 36.0, "path: ends within reach radius")
	# Стена с проходом снизу: путь обязан обойти стену.
	var wall_room := _synthetic_room(20, 15)
	(wall_room["solids"] as Array).append(Rect2(160, 0, 16, 200))
	var solids: Array = wall_room["solids"]
	var detour: Array = Nav.find_path_to_point(wall_room, Vector2(80, 80), Vector2(240, 80), 36.0)
	_check(not detour.is_empty(), "path: detour around wall exists")
	_check(_waypoints_walkable(bounds, solids, detour), "path: detour waypoints walkable")
	var max_y := 0.0
	for raw_wp in detour:
		max_y = maxf(max_y, (raw_wp as Vector2).y)
	_check(max_y >= 200.0, "path: detour goes through bottom gap (max y %.1f)" % max_y)
	var monotone_steps := true
	for index in range(1, detour.size()):
		var delta := (detour[index] as Vector2) - (detour[index - 1] as Vector2)
		if absf(delta.x) + absf(delta.y) > 8.001 or (absf(delta.x) > 0.001 and absf(delta.y) > 0.001):
			monotone_steps = false
			break
	_check(monotone_steps, "path: waypoints are 4-directional 8 px grid steps")
	# Непроходимая стена на всю высоту -> пути нет.
	var blocked_room := _synthetic_room(20, 15)
	(blocked_room["solids"] as Array).append(Rect2(160, 0, 16, 240))
	_check(Nav.find_path_to_point(blocked_room, Vector2(80, 80), Vector2(240, 80), 36.0).is_empty(), "path: full wall -> no path")
	# Путь к прямоугольной зоне выхода (пересечение коллайдера с rect).
	var exit_rect := Rect2(0, 96, 16, 48)
	var exit_path: Array = Nav.find_path_to_rect(room, Vector2(100, 100), exit_rect)
	_check(not exit_path.is_empty(), "path: path to exit rect exists")
	if not exit_path.is_empty():
		var last: Vector2 = exit_path[exit_path.size() - 1] as Vector2
		var feet := Rect2(last.x - 6.0, last.y - 10.0, 12.0, 10.0)
		_check(feet.intersects(exit_rect), "path: exit path ends intersecting exit rect (%s)" % str(last))
	# Детерминизм: одинаковые входы -> одинаковый путь.
	var first_path: Array = Nav.find_path_to_point(wall_room, Vector2(80, 80), Vector2(240, 80), 36.0)
	var second_path: Array = Nav.find_path_to_point(wall_room, Vector2(80, 80), Vector2(240, 80), 36.0)
	_check(first_path == second_path, "path: identical inputs -> identical path")
	# Направление шага к waypoint.
	var intent := Nav.move_intent_toward(Vector2(0, 0), Vector2(10, 0))
	_check(is_equal_approx(intent.x, 1.0) and is_equal_approx(intent.y, 0.0), "path: move_intent_toward normalized (%s)" % str(intent))
	_check(Nav.move_intent_toward(Vector2(1, 1), Vector2(1, 1)) == Vector2.ZERO, "path: zero vector at waypoint")

func _test_blocked_rects() -> void:
	var room := _synthetic_room(20, 15)
	# Единственный коридор перекрыт запретной зоной (avoid_combat) -> пути нет.
	var corridor := _synthetic_room(20, 15)
	(corridor["solids"] as Array).append(Rect2(160, 0, 16, 120))
	(corridor["solids"] as Array).append(Rect2(160, 136, 16, 104))
	var blocked_rect := Rect2(156, 112, 24, 32)
	_check(not Nav.find_path_to_point(corridor, Vector2(80, 60), Vector2(240, 60), 36.0).is_empty(), "blocked: corridor gap passable without block")
	_check(Nav.find_path_to_point(corridor, Vector2(80, 60), Vector2(240, 60), 36.0, [blocked_rect]).is_empty(), "blocked: avoid rect closes corridor")
	# В свободной комнате запретная зона не мешает обходу.
	var around: Array = Nav.find_path_to_point(room, Vector2(80, 80), Vector2(240, 80), 36.0, [Rect2(144, 40, 32, 80)])
	_check(not around.is_empty(), "blocked: detour around avoid rect exists")
	_check(_waypoints_walkable(room["bounds_px"] as Rect2, [], around, [Rect2(144, 40, 32, 80)]), "blocked: detour avoids blocked rect")

func _test_floor_001_rooms() -> void:
	var model := _load_model("floor_001")
	_check(not model.is_empty(), "floor_001: model loads")
	if model.is_empty():
		return
	var rooms: Dictionary = model.get("rooms", {})
	var expectations := {
		"room_entrance_hall": ["object_camp_remains"],
		"room_training_hall": ["object_gear_alpha", "object_chest_training", "object_training_inscription", "object_trap_training"],
		"room_ruined_corridors": ["object_save_crystal", "object_chest_corridors", "object_trap_corridor"],
		"room_mechanical_bridge": ["object_gear_beta", "object_bridge_hint", "object_closed_door"],
		"room_archive": ["object_archive_note_1", "object_chest_archive", "object_secret_wall"],
		"room_guardian_hall": ["object_guardian_seal"],
		"room_secret_vault": ["object_chest_secret_vault"],
	}
	for raw_room_id in expectations.keys():
		var room_id := String(raw_room_id)
		_check(rooms.has(room_id), "floor_001: room %s present" % room_id)
		if not rooms.has(room_id):
			continue
		var room: Dictionary = rooms[room_id]
		var grid: Dictionary = Nav.build_grid(room)
		_check(Nav.grid_ready(grid), "floor_001: %s grid ready" % room_id)
		var spawns: Dictionary = room.get("spawns", {})
		var keys: Array = spawns.keys()
		keys.sort()
		if keys.is_empty():
			_check(false, "floor_001: %s has spawn" % room_id)
			continue
		var from_pos: Vector2 = spawns[String(keys[0])] as Vector2
		var expected_items: Array = expectations[raw_room_id]
		for raw_object_id in expected_items:
			var object_id := String(raw_object_id)
			var found_pos := Vector2.ZERO
			var found := false
			for raw_item in (room.get("objects", []) as Array):
				if typeof(raw_item) != TYPE_DICTIONARY:
					continue
				var item: Dictionary = raw_item
				if String(item.get("id", "")) == object_id:
					found_pos = item.get("position", Vector2.ZERO) as Vector2
					found = true
					break
			_check(found, "floor_001: %s/%s exists in room" % [room_id, object_id])
			if not found:
				continue
			var path: Array = Nav.find_path_to_point(room, from_pos, found_pos, Nav.INTERACT_RANGE_PX - Nav.INTERACT_MARGIN_PX)
			_check(not path.is_empty(), "floor_001: path %s -> %s exists" % [room_id, object_id])
			if not path.is_empty():
				_check(_waypoints_walkable(room.get("bounds_px", Rect2()) as Rect2, room.get("solids", []) as Array, path), "floor_001: %s -> %s waypoints walkable" % [room_id, object_id])
