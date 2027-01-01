extends SceneTree
## Этап 7a: контент пространственного хаба «Приют Подножия» (вид сверху).
## Проверяет: все 10 точек data/hub_locations.json представлены в camp_foothold
## ровно по одному объекту с hub_location_id, у каждой точки есть спрайт и
## коллизия, каждая достижима из точки входа (доменный BFS 4 px + реальное
## взаимодействие ExplorationService), валидатор FloorContentLoader ловит
## дубликаты/пропуски/неизвестные id/недостижимость/недостижимый переход и
## некорректные типы; границы слоёв (loader без UI/сессий).

const ContentRegistry = preload("res://scripts/infrastructure/content/content_registry.gd")
const FloorContentAdapter = preload("res://scripts/infrastructure/content/floor_content_adapter.gd")
const FloorContentLoader = preload("res://scripts/infrastructure/content/floor_content_loader.gd")
const ExplorationService = preload("res://scripts/domain/exploration/exploration_service.gd")
const HubLoader = preload("res://scripts/infrastructure/hub_loader.gd")

const TEST_BASE := "user://spatial_hub_content_tests/content"
const INTERACT_RANGE := 40.0
const PLAYER_HALF_WIDTH := 6.0
const PLAYER_HEIGHT := 10.0
const STEP := 4.0

var _passed := 0
var _failed := 0

func _init() -> void:
	_test_real_hub_content()
	_test_real_reachability()
	_test_fixture_positive()
	_test_fixture_duplicate_and_missing()
	_test_fixture_unknown_id()
	_test_fixture_unreachable_object()
	_test_fixture_exit_unreachable()
	_test_fixture_bad_types()
	_test_fixture_coverage_disabled()
	_test_fixture_hub_unavailable()
	_test_boundaries()
	_cleanup()
	print("\nSpatial hub content tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _codes(errors: Array) -> String:
	var codes: Array = []
	for raw in errors:
		if typeof(raw) == TYPE_DICTIONARY:
			codes.append(String((raw as Dictionary).get("code", "?")))
	return str(codes)

func _has_code(errors: Array, code: String) -> bool:
	for raw in errors:
		if typeof(raw) == TYPE_DICTIONARY and String((raw as Dictionary).get("code", "")) == code:
			return true
	return false

# --- Реальный контент -------------------------------------------------------------

func _load_real_camp() -> Dictionary:
	var registry = ContentRegistry.new()
	var adapter = FloorContentAdapter.new()
	adapter.register(registry)
	var loaded_ok: bool = registry.load_manifest()
	var result: Dictionary = adapter.load_floor(registry, "camp_foothold")
	result["registry"] = registry
	result["adapter"] = adapter
	result["manifest_ok"] = loaded_ok
	return result

func _hub_ids_from_content() -> Array:
	var hub_content: Dictionary = HubLoader.new().load_hub()
	var ids: Array = []
	for raw in (hub_content.get("locations", []) as Array):
		if typeof(raw) == TYPE_DICTIONARY:
			ids.append(String((raw as Dictionary).get("id", "")))
	return ids

func _test_real_hub_content() -> void:
	var result := _load_real_camp()
	_check(bool(result.get("manifest_ok", false)), "real: manifest loads")
	_check(bool(result.get("ok", false)), "real: camp_foothold loads clean (%s)" % _codes(result.get("errors", [])))
	var model: Dictionary = result.get("model", {})
	var hub_content := HubLoader.new().load_hub()
	var hub_locations: Dictionary = model.get("hub_locations", {})
	var content_ids := _hub_ids_from_content()
	_check(content_ids.size() == 10, "real: data/hub_locations.json has 10 points (%d)" % content_ids.size())
	_check(hub_locations.size() == 10, "real: floor maps 10 hub points (%d)" % hub_locations.size())
	var expected_ids := [
		"hub_summon_circle", "hub_tavern", "hub_merchant", "hub_barracks", "hub_mission_board",
		"hub_tower_gate", "hub_kitchen", "hub_forge", "hub_workshop", "hub_infirmary"
	]
	for hub_id in expected_ids:
		_check(hub_locations.has(hub_id), "real: hub point %s represented" % hub_id)
		_check(content_ids.has(hub_id), "real: hub point %s declared in hub_locations.json" % hub_id)
	# Каждая точка — ровно один объект с hub_location_id, без дублей и «лишних» id.
	var seen := {}
	var objects_by_id: Dictionary = {}
	for raw_room_id in (model.get("rooms", {}) as Dictionary).keys():
		var room: Dictionary = (model.get("rooms", {}) as Dictionary)[raw_room_id]
		for raw_item in (room.get("objects", []) as Array):
			var item: Dictionary = raw_item
			objects_by_id[String(item.get("id", ""))] = item
			var hub_id := String(item.get("hub_location_id", "")).strip_edges()
			if hub_id.is_empty():
				continue
			_check(not seen.has(hub_id), "real: hub_location_id %s unique (%s vs %s)" % [hub_id, String(seen.get(hub_id, "")), String(item.get("id", ""))])
			seen[hub_id] = String(item.get("id", ""))
	_check(seen.size() == 10, "real: exactly 10 hub objects (%d)" % seen.size())
	# Объекты точек: type, взаимодействие, спрайт в окружении и PNG на диске.
	var env: Dictionary = model.get("environment", {})
	var env_sprites: Dictionary = env.get("sprites", {})
	for hub_id in expected_ids:
		var info: Dictionary = hub_locations.get(hub_id, {})
		var object_id := String(info.get("object_id", ""))
		var object: Dictionary = objects_by_id.get(object_id, {})
		_check(not object.is_empty(), "real: %s -> object %s exists" % [hub_id, object_id])
		if object.is_empty():
			continue
		_check(String(object.get("hub_location_id", "")) == hub_id, "real: %s object hub_location_id (%s)" % [hub_id, String(object.get("hub_location_id", ""))])
		var interaction: Dictionary = object.get("interaction", {})
		_check(not String(interaction.get("prompt", "")).is_empty() and not (interaction.get("lines", []) as Array).is_empty(), "real: %s has prompt and dialogue lines" % hub_id)
		var sprite_key := String(object.get("sprite_key", ""))
		_check(env_sprites.has(sprite_key), "real: %s sprite '%s' declared in env_camp_foothold" % [hub_id, sprite_key])
		if env_sprites.has(sprite_key):
			var sprite_path := String(env_sprites[sprite_key])
			if not sprite_path.begins_with("res://"):
				sprite_path = "res://content/" + sprite_path
			_check(FileAccess.file_exists(sprite_path), "real: %s sprite PNG exists (%s)" % [hub_id, sprite_path])
		var placed_position: Vector2 = info.get("position", Vector2.ZERO)
		_check(placed_position != Vector2.ZERO, "real: %s placed at %s" % [hub_id, str(placed_position)])
	# Все точки — визуальные объекты/здания с коллизией рядом (здание/круг/доска/шатёр/Врата).
	for raw_room_id in (model.get("rooms", {}) as Dictionary).keys():
		var room: Dictionary = (model.get("rooms", {}) as Dictionary)[raw_room_id]
		var solids: Array = room.get("solids", [])
		for raw_item in (room.get("objects", []) as Array):
			var item: Dictionary = raw_item
			var hub_id := String(item.get("hub_location_id", "")).strip_edges()
			if hub_id.is_empty():
				continue
			var pos: Vector2 = item.get("position", Vector2.ZERO)
			var near := false
			for raw_solid in solids:
				var solid: Rect2 = raw_solid
				if solid.position.x - 24.0 <= pos.x and pos.x <= solid.end.x + 24.0 and solid.end.y <= pos.y + 0.01 and pos.y - solid.end.y <= 32.0:
					near = true
					break
			_check(near, "real: %s has collision at the building (%s)" % [hub_id, str(pos)])
	# Типы: здания/круг/Врата/доска/шатёр.
	_check(String((objects_by_id.get("object_tavern", {}) as Dictionary).get("type", "")) == "building", "real: tavern type building")
	_check(String((objects_by_id.get("object_summon_circle", {}) as Dictionary).get("type", "")) == "building", "real: summon circle type building")
	_check(String((objects_by_id.get("object_gate", {}) as Dictionary).get("interaction", {}).get("travel_to", "")) == "floors/floor_001", "real: tower gate still travels to floor_001")
	# Окружение: 19 спрайтов (10 базовых + 9 хаба); названия точек хаба совпадают с контентом.
	_check(env_sprites.size() == 19, "real: 19 env sprites (%d)" % env_sprites.size())
	var hub_name := String((hub_content.get("hub", {}) as Dictionary).get("name", ""))
	_check(hub_name == "Приют Подножия", "real: hub content name «Приют Подножия» (%s)" % hub_name)
	for raw_loca in (hub_content.get("locations", []) as Array):
		if typeof(raw_loca) != TYPE_DICTIONARY:
			continue
		var loca: Dictionary = raw_loca
		var loc_id := String(loca.get("id", ""))
		var info: Dictionary = hub_locations.get(loc_id, {})
		var object_id := String(info.get("object_id", ""))
		var object: Dictionary = objects_by_id.get(object_id, {})
		_check(not object.is_empty() and not String(object.get("name", "")).is_empty(), "real: %s mapped to named object (%s)" % [loc_id, String(object.get("name", ""))])

# --- Достижимость всех 10 точек (доменный BFS 4 px) ---------------------------------

func _player_rect_at(pos: Vector2) -> Rect2:
	return Rect2(pos.x - PLAYER_HALF_WIDTH, pos.y - PLAYER_HEIGHT, PLAYER_HALF_WIDTH * 2.0, PLAYER_HEIGHT)

func _walkable(room: Dictionary, pos: Vector2) -> bool:
	var bounds: Rect2 = room.get("bounds_px", Rect2())
	var rect := _player_rect_at(pos)
	if not bounds.encloses(rect):
		return false
	for raw_solid in (room.get("solids", []) as Array):
		if rect.intersects(raw_solid as Rect2):
			return false
	return true

func _exit_permitted(exit: Dictionary, flags: Dictionary) -> bool:
	for raw_flag in (exit.get("requires_flags", []) as Array):
		if not flags.has(String(raw_flag)):
			return false
	return true

## BFS по сетке 4 px с учётом коллайдера игрока (12×10), коллизий, границ и
## переходов без требований. Возвращает достижимые позиции по комнатам:
## {room_id: Array[Vector2]} (для проверки достижимости точек/выходов).
func _reachable_positions(model: Dictionary) -> Dictionary:
	var rooms: Dictionary = model.get("rooms", {})
	var entry: Dictionary = model.get("entry", {})
	var start_room := String(entry.get("room_id", ""))
	var entry_room: Dictionary = rooms.get(start_room, {})
	var spawn_pos: Vector2 = (entry_room.get("spawns", {}) as Dictionary).get(String(entry.get("spawn_id", "")), Vector2.ZERO)
	var visited := {}
	var per_room := {}
	var queue: Array = []
	var start_key := "%s|%d|%d" % [start_room, int(round(spawn_pos.x / STEP)), int(round(spawn_pos.y / STEP))]
	visited[start_key] = true
	queue.append({"room": start_room, "pos": spawn_pos})
	_check(_walkable(entry_room, spawn_pos), "reachability: entry spawn walkable")
	while not queue.is_empty():
		var state: Dictionary = queue.pop_front()
		var room_id := String(state["room"])
		var pos: Vector2 = state["pos"]
		if not per_room.has(room_id):
			per_room[room_id] = []
		(per_room[room_id] as Array).append(pos)
		var room: Dictionary = rooms.get(room_id, {})
		# Переходы: пересечение зоны выхода → спавн целевой комнаты.
		for raw_exit in (room.get("exits", []) as Array):
			var exit: Dictionary = raw_exit
			if not _exit_permitted(exit, {}):
				continue
			var exit_rect: Rect2 = exit.get("rect", Rect2())
			if not _player_rect_at(pos).intersects(exit_rect):
				continue
			var to_room := String(exit.get("to_room_ref", ""))
			var target_id := to_room.get_file()
			var spawn_id := String(exit.get("to_spawn_id", ""))
			var target_room: Dictionary = rooms.get(target_id, {})
			if target_room.is_empty():
				continue
			if not (target_room.get("spawns", {}) as Dictionary).has(spawn_id):
				continue
			var target_pos: Vector2 = (target_room.get("spawns", {}) as Dictionary)[spawn_id]
			var target_key := "%s|%d|%d" % [target_id, int(round(target_pos.x / STEP)), int(round(target_pos.y / STEP))]
			if not visited.has(target_key):
				visited[target_key] = true
				queue.append({"room": target_id, "pos": target_pos})
		for offset in [Vector2(STEP, 0.0), Vector2(-STEP, 0.0), Vector2(0.0, STEP), Vector2(0.0, -STEP)]:
			var next_pos: Vector2 = pos + offset
			var key := "%s|%d|%d" % [room_id, int(round(next_pos.x / STEP)), int(round(next_pos.y / STEP))]
			if visited.has(key):
				continue
			if not _walkable(room, next_pos):
				continue
			visited[key] = true
			queue.append({"room": room_id, "pos": next_pos})
	return per_room

func _test_real_reachability() -> void:
	var result := _load_real_camp()
	var model: Dictionary = result.get("model", {})
	var per_room: Dictionary = _reachable_positions(model)
	_check(per_room.has("room_camp_center") and per_room.has("room_gate_path"), "reachability: base rooms reachable")
	_check(per_room.has("room_tavern_market"), "reachability: tavern_market reachable from entry")
	_check(per_room.has("room_craft_row"), "reachability: craft_row reachable from entry")
	var hub_locations: Dictionary = model.get("hub_locations", {})
	# Каждая точка достижима в пределах радиуса взаимодействия 40 px (и в домене).
	var service = ExplorationService.new()
	_check(service.configure(model), "reachability: domain configures camp")
	for raw_hub_id in hub_locations.keys():
		var hub_id := String(raw_hub_id)
		var info: Dictionary = hub_locations[raw_hub_id]
		var room_id := String(info.get("room_id", ""))
		var obj_pos: Vector2 = info.get("position", Vector2.ZERO)
		var best_pos := Vector2.INF
		var best_dist := INF
		for raw_pos in (per_room.get(room_id, []) as Array):
			var pos: Vector2 = raw_pos
			var distance: float = pos.distance_to(obj_pos)
			if distance <= INTERACT_RANGE + 0.001 and distance < best_dist:
				best_dist = distance
				best_pos = pos
		_check(best_pos != Vector2.INF, "reachability: %s reachable within 40 px (room %s)" % [hub_id, room_id])
		if best_pos == Vector2.INF:
			continue
		# Реальное взаимодействие домена из достижимой позиции.
		var fresh = ExplorationService.new()
		fresh.configure(model)
		_check(fresh.restore_position(room_id, best_pos, "down"), "reachability: %s restore_position (%s)" % [hub_id, str(best_pos)])
		var interaction: Dictionary = fresh.interact()
		_check(bool(interaction.get("ok", false)), "reachability: %s interact ok (%s)" % [hub_id, String(interaction.get("reason", ""))])
		_check(String(interaction.get("hub_location_id", "")) == hub_id, "reachability: %s interaction hub_location_id (%s)" % [hub_id, String(interaction.get("hub_location_id", ""))])
	# Врата ведут на этаж 1 (travel_to), остальные точки — без перехода.
	var gate_object := _gate_object(model)
	var gate_travel := String((gate_object.get("interaction", {}) as Dictionary).get("travel_to", ""))
	_check(gate_travel == "floors/floor_001", "reachability: tower gate interaction travels to floor_001 (%s)" % gate_travel)

func _gate_object(model: Dictionary) -> Dictionary:
	var info: Dictionary = (model.get("hub_locations", {}) as Dictionary).get("hub_tower_gate", {})
	var room: Dictionary = (model.get("rooms", {}) as Dictionary).get(String(info.get("room_id", "")), {})
	for raw_item in (room.get("objects", []) as Array):
		var item: Dictionary = raw_item
		if String(item.get("hub_location_id", "")) == "hub_tower_gate":
			return item
	return {}

# --- Фикстуры ---------------------------------------------------------------------

func _write_png(path: String, width: int, height: int) -> void:
	var image := Image.create(width, height, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.2, 0.6, 0.3, 1.0))
	var full := TEST_BASE.path_join(path)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(full.get_base_dir()))
	var file := FileAccess.open(full, FileAccess.WRITE)
	if file != null:
		file.store_buffer(image.save_png_to_buffer())
		file.close()

func _write_json(path: String, data: Dictionary) -> void:
	var full := TEST_BASE.path_join(path)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(full.get_base_dir()))
	var file := FileAccess.open(full, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(data, "  ", false))
		file.close()

func _fixture_floor() -> Dictionary:
	return {
		"schema_version": 1,
		"id": "floor_test",
		"kind": "location",
		"type": "camp",
		"name": "Тестовый хаб",
		"description": "Фикстура пространственного хаба",
		"config": {
			"environment_ref": "environments/env_test",
			"theme": "test",
			"tile_size": 16,
			"scene": "res://scenes/world/camp_foothold.tscn",
			"music_ref": null,
			"battle_rules_ref": null,
			"hub_coverage": true
		},
		"rooms": [
			"floors/floor_test/rooms/room_a",
			"floors/floor_test/rooms/room_b"
		],
		"objects": [
			"floors/floor_test/objects/object_hub_a",
			"floors/floor_test/objects/object_hub_b"
		],
		"npcs": [],
		"encounters": [],
		"rewards": [],
		"entry_point": {"room_ref": "floors/floor_test/rooms/room_a", "spawn_id": "spawn_a"}
	}

func _fixture_env() -> Dictionary:
	return {
		"schema_version": 1,
		"id": "env_test",
		"name": "Тестовое окружение",
		"description": "Фикстура",
		"kind": "camp",
		"tile_size": 16,
		"tileset": {
			"sheet": "environments/env_test/tileset.png",
			"columns": 2,
			"rows": 1,
			"tiles": {"ground": {"col": 0, "row": 0}, "wall": {"col": 1, "row": 0}}
		},
		"sprites": {"building": "environments/env_test/sprites/building.png"},
		"palette": ["#112233", "#445566"],
		"ambient_light": "#ffffff",
		"weather": [],
		"music_ref": null,
		"ambient_ref": null
	}

func _fixture_room_a(collisions: Array = [], exits_override: Variant = null) -> Dictionary:
	var exits: Array = [
		{
			"id": "exit_to_b",
			"title": "В комнату B",
			"kind": "zone",
			"rect": {"x": 280, "y": 0, "w": 40, "h": 32},
			"to_room_ref": "floors/floor_test/rooms/room_b",
			"to_spawn_id": "spawn_b",
			"to_floor_ref": null,
			"requires": {},
			"blocked_message": ""
		}
	]
	if exits_override != null:
		exits = exits_override
	return {
		"schema_version": 1,
		"id": "room_a",
		"floor_id": "floor_test",
		"title": "Комната A",
		"kind": "open",
		"description": "Фикстура",
		"size": {"w": 20, "h": 12},
		"layers": {"ground": {"fill": "ground", "patches": []}, "decor": {"tiles": []}},
		"collisions": collisions,
		"spawns": [{"id": "spawn_a", "x": 80, "y": 96}],
		"objects": [
			{"ref": "floors/floor_test/objects/object_hub_a", "position": {"x": 120, "y": 96}},
			{"ref": "floors/floor_test/objects/object_hub_b", "position": {"x": 220, "y": 96}}
		],
		"npcs": [],
		"props": [],
		"exits": exits,
		"triggers": []
	}

func _fixture_room_b() -> Dictionary:
	return {
		"schema_version": 1,
		"id": "room_b",
		"floor_id": "floor_test",
		"title": "Комната B",
		"kind": "open",
		"description": "Фикстура",
		"size": {"w": 20, "h": 12},
		"layers": {"ground": {"fill": "ground", "patches": []}, "decor": {"tiles": []}},
		"collisions": [],
		"spawns": [{"id": "spawn_b", "x": 80, "y": 96}],
		"objects": [],
		"npcs": [],
		"props": [],
		"exits": [],
		"triggers": []
	}

func _fixture_hub_object(object_id: String, hub_location_id: Variant) -> Dictionary:
	var data := {
		"schema_version": 1,
		"id": object_id,
		"type": "building",
		"name": "Точка " + object_id,
		"description": "Фикстура точки хаба",
		"sprite_key": "building",
		"persistence_id": "floors/floor_test/objects/" + object_id,
		"interaction": {
			"prompt": "Осмотреть",
			"action": "inspect",
			"requires": {},
			"consumes": false,
			"grants": {"flags": []},
			"lines": ["Фикстура"]
		},
		"state": {"initial": "ready"}
	}
	if hub_location_id != null:
		data["hub_location_id"] = hub_location_id
	return data

func _write_fixture(mutator: Callable = Callable()) -> String:
	if DirAccess.open(TEST_BASE) != null:
		_cleanup()
	_write_json("manifest.json", {"schema_version": 1, "content_version": "9.9.9", "kinds": ["floors", "environments"]})
	_write_png("environments/env_test/tileset.png", 32, 16)
	_write_png("environments/env_test/sprites/building.png", 16, 16)
	_write_json("environments/index.json", {"schema_version": 1, "kind": "environments", "entries": [{"id": "env_test", "path": "environments/env_test.json"}]})
	_write_json("environments/env_test.json", _fixture_env())
	_write_json("floors/index.json", {"schema_version": 1, "kind": "floors", "entries": [{"id": "floor_test", "path": "floors/floor_test/floor.json"}]})
	_write_json("floors/floor_test/floor.json", _fixture_floor())
	_write_json("floors/floor_test/map/map.json", {
		"schema_version": 1,
		"floor_id": "floor_test",
		"tile_size": 16,
		"tileset_ref": "environments/env_test",
		"rooms": ["floors/floor_test/rooms/room_a", "floors/floor_test/rooms/room_b"],
		"entry": {"room_ref": "floors/floor_test/rooms/room_a", "spawn_id": "spawn_a"}
	})
	_write_json("floors/floor_test/rooms/room_a.json", _fixture_room_a())
	_write_json("floors/floor_test/rooms/room_b.json", _fixture_room_b())
	_write_json("floors/floor_test/objects/object_hub_a.json", _fixture_hub_object("object_hub_a", "hub_a"))
	_write_json("floors/floor_test/objects/object_hub_b.json", _fixture_hub_object("object_hub_b", "hub_b"))
	if mutator.is_valid():
		mutator.call(TEST_BASE)
	return TEST_BASE

func _load_fixture(base: String, hub_data: Variant = null) -> Dictionary:
	var registry = ContentRegistry.new()
	registry.configure(base, {})
	if hub_data != null:
		registry.set_legacy_data("hub", hub_data)
	var adapter = FloorContentAdapter.new()
	adapter.register(registry)
	if not registry.load_manifest():
		return {"ok": false, "errors": registry.errors().duplicate(true), "model": {}, "registry": registry}
	var result: Dictionary = adapter.load_floor(registry, "floor_test")
	result["registry"] = registry
	return result

func _fixture_hub_data() -> Dictionary:
	return {
		"hub": {"id": "hub_test", "name": "Тестовый хаб", "tagline": "Фикстура"},
		"locations": [
			{"id": "hub_a", "name": "Точка A"},
			{"id": "hub_b", "name": "Точка B"}
		]
	}

func _test_fixture_positive() -> void:
	var base := _write_fixture()
	var result := _load_fixture(base, _fixture_hub_data())
	_check(bool(result.get("ok", false)), "fixture: positive hub floor loads clean (%s)" % _codes(result.get("errors", [])))
	var model: Dictionary = result.get("model", {})
	var hub_locations: Dictionary = model.get("hub_locations", {})
	_check(hub_locations.size() == 2 and hub_locations.has("hub_a") and hub_locations.has("hub_b"), "fixture: hub locations mapped")
	_check(String((model.get("objects", {}) as Dictionary).get("object_hub_a", {}).get("hub_location_id", "")) == "hub_a", "fixture: object model carries hub_location_id")
	var service = ExplorationService.new()
	_check(service.configure(model), "fixture: domain configures hub floor")
	var placed_ok: bool = service.restore_position("room_a", Vector2(120, 104), "up")
	var interaction: Dictionary = service.interact() if placed_ok else {}
	_check(placed_ok and bool(interaction.get("ok", false)) and String(interaction.get("hub_location_id", "")) == "hub_a", "fixture: domain interaction exposes hub_location_id")

func _test_fixture_duplicate_and_missing() -> void:
	var base := _write_fixture(func(b: String) -> void:
		_write_json("floors/floor_test/objects/object_hub_b.json", _fixture_hub_object("object_hub_b", "hub_a"))
	)
	var errors: Array = _load_fixture(base, _fixture_hub_data()).get("errors", [])
	_check(_has_code(errors, "duplicate_hub_location"), "fixture duplicate: duplicate_hub_location (%s)" % _codes(errors))
	_check(_has_code(errors, "hub_location_missing"), "fixture duplicate: missing hub_b reported (%s)" % _codes(errors))
	base = _write_fixture(func(b: String) -> void:
		_write_json("floors/floor_test/objects/object_hub_b.json", _fixture_hub_object("object_hub_b", null))
	)
	errors = _load_fixture(base, _fixture_hub_data()).get("errors", [])
	_check(_has_code(errors, "hub_location_missing") and not _has_code(errors, "duplicate_hub_location"), "fixture missing: hub_location_missing only (%s)" % _codes(errors))

func _test_fixture_unknown_id() -> void:
	var base := _write_fixture(func(b: String) -> void:
		_write_json("floors/floor_test/objects/object_hub_b.json", _fixture_hub_object("object_hub_b", "hub_unknown"))
	)
	var errors: Array = _load_fixture(base, _fixture_hub_data()).get("errors", [])
	_check(_has_code(errors, "unknown_ref"), "fixture unknown: unknown hub id rejected (%s)" % _codes(errors))

func _test_fixture_unreachable_object() -> void:
	# Точка hub_b замурована в стене (тайлы 14..19 × 4..9): подойти в радиусе 40 px нельзя.
	var base := _write_fixture(func(b: String) -> void:
		var room := _fixture_room_a([{"x": 14, "y": 4, "w": 6, "h": 6}])
		(room["objects"] as Array)[1]["position"] = {"x": 280, "y": 120}
		_write_json("floors/floor_test/rooms/room_a.json", room)
	)
	var errors: Array = _load_fixture(base, _fixture_hub_data()).get("errors", [])
	_check(_has_code(errors, "hub_location_unreachable"), "fixture unreachable: hub_location_unreachable (%s)" % _codes(errors))

func _test_fixture_exit_unreachable() -> void:
	# Переход в комнату B перекрыт стеной у зоны выхода (тайлы 14..20 × 0..4).
	var base := _write_fixture(func(b: String) -> void:
		var room := _fixture_room_a([{"x": 14, "y": 0, "w": 6, "h": 4}])
		_write_json("floors/floor_test/rooms/room_a.json", room)
	)
	var errors: Array = _load_fixture(base, _fixture_hub_data()).get("errors", [])
	_check(_has_code(errors, "exit_unreachable"), "fixture exit: exit_unreachable (%s)" % _codes(errors))

func _test_fixture_bad_types() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var floor_data := _fixture_floor()
		(floor_data["config"] as Dictionary)["hub_coverage"] = "yes"
		_write_json("floors/floor_test/floor.json", floor_data)
	)
	var errors: Array = _load_fixture(base, _fixture_hub_data()).get("errors", [])
	_check(_has_code(errors, "bad_type"), "fixture types: hub_coverage string -> bad_type (%s)" % _codes(errors))
	base = _write_fixture(func(b: String) -> void:
		_write_json("floors/floor_test/objects/object_hub_a.json", _fixture_hub_object("object_hub_a", 5))
	)
	errors = _load_fixture(base, _fixture_hub_data()).get("errors", [])
	_check(_has_code(errors, "bad_type"), "fixture types: hub_location_id number -> bad_type (%s)" % _codes(errors))
	base = _write_fixture(func(b: String) -> void:
		_write_json("floors/floor_test/objects/object_hub_a.json", _fixture_hub_object("object_hub_a", "Hub-A"))
	)
	errors = _load_fixture(base, _fixture_hub_data()).get("errors", [])
	_check(_has_code(errors, "bad_id"), "fixture types: hub_location_id bad slug -> bad_id (%s)" % _codes(errors))

func _test_fixture_coverage_disabled() -> void:
	# config.hub_coverage = false: полная проверка покрытия/достижимости выключена
	# (hub_location_id валидируется только как slug/известность), недостижимая
	# точка не блокирует загрузку локации.
	var base := _write_fixture(func(b: String) -> void:
		var floor_data := _fixture_floor()
		(floor_data["config"] as Dictionary)["hub_coverage"] = false
		_write_json("floors/floor_test/floor.json", floor_data)
		var room := _fixture_room_a([{"x": 14, "y": 4, "w": 6, "h": 6}])
		(room["objects"] as Array)[1]["position"] = {"x": 280, "y": 120}
		_write_json("floors/floor_test/rooms/room_a.json", room)
	)
	var result := _load_fixture(base, _fixture_hub_data())
	_check(bool(result.get("ok", false)), "fixture coverage off: hub floor loads without full hub checks (%s)" % _codes(result.get("errors", [])))
	var errors: Array = result.get("errors", [])
	_check(not _has_code(errors, "hub_location_unreachable") and not _has_code(errors, "hub_location_missing"), "fixture coverage off: no reachability/coverage errors (%s)" % _codes(errors))
	# Неизвестный hub_location_id при выключенной проверке всё ещё отклоняется.
	base = _write_fixture(func(b: String) -> void:
		var floor_data := _fixture_floor()
		(floor_data["config"] as Dictionary)["hub_coverage"] = false
		_write_json("floors/floor_test/floor.json", floor_data)
		_write_json("floors/floor_test/objects/object_hub_b.json", _fixture_hub_object("object_hub_b", "hub_unknown"))
	)
	errors = _load_fixture(base, _fixture_hub_data()).get("errors", [])
	_check(_has_code(errors, "unknown_ref"), "fixture coverage off: unknown hub id still rejected (%s)" % _codes(errors))

func _test_fixture_hub_unavailable() -> void:
	var base := _write_fixture()
	var registry = ContentRegistry.new()
	registry.configure(base, {})
	registry.set_legacy_data("hub", {})
	registry.set_legacy_attempted("hub", true)
	var adapter = FloorContentAdapter.new()
	adapter.register(registry)
	_check(registry.load_manifest(), "fixture unavailable: manifest loads")
	var result: Dictionary = adapter.load_floor(registry, "floor_test")
	var errors: Array = result.get("errors", [])
	_check(not bool(result.get("ok", true)) and _has_code(errors, "hub_unavailable"), "fixture unavailable: hub_unavailable (%s)" % _codes(errors))

func _test_boundaries() -> void:
	var loader_source := FileAccess.get_file_as_string("res://scripts/infrastructure/content/floor_content_loader.gd")
	for forbidden in ["GameSession", "TileMapLayer", "Camera2D", "CharacterBody2D", "get_tree", "OS.get_name", "button.new"]:
		_check(not loader_source.contains(forbidden), "boundary: floor_content_loader.gd free of %s" % forbidden)
	_check(loader_source.contains("hub_coverage") and loader_source.contains("duplicate_hub_location") and loader_source.contains("hub_location_unreachable"), "boundary: loader validates hub coverage and reachability")
	var service_source := FileAccess.get_file_as_string("res://scripts/domain/exploration/exploration_service.gd")
	_check(service_source.contains("\"hub_location_id\""), "boundary: exploration service exposes hub_location_id in interaction result")

func _cleanup() -> void:
	_remove_dir(TEST_BASE)

func _remove_dir(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while not entry.is_empty():
		var child := path.path_join(entry)
		if dir.current_is_dir():
			_remove_dir(child)
		else:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(child))
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
