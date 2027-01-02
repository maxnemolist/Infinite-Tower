extends SceneTree
## Этап 2A: загрузчик и валидатор мира (FloorContentLoader / FloorContentAdapter).
## Позитивные проверки реального контента (окружение env_camp_foothold, лагерь
## camp_foothold) и негативные фикстуры: схемы, ссылки, границы, спавны в
## проходимой зоне, переходы, объекты, NPC, встречи, награды, файлы тайлов.

const ContentRegistry = preload("res://scripts/infrastructure/content/content_registry.gd")
const FloorContentAdapter = preload("res://scripts/infrastructure/content/floor_content_adapter.gd")
const FloorContentLoader = preload("res://scripts/infrastructure/content/floor_content_loader.gd")
const ExplorationService = preload("res://scripts/domain/exploration/exploration_service.gd")

const TEST_BASE := "user://floor_content_tests/content"

var _passed := 0
var _failed := 0

func _init() -> void:
	_test_real_content()
	_test_real_validation()
	_test_fixture_positive()
	_test_fixture_missing_room()
	_test_fixture_spawn_blocked()
	_test_fixture_spawn_out_of_bounds()
	_test_fixture_unknown_tile()
	_test_fixture_exit_unknown_room()
	_test_fixture_exit_unknown_spawn()
	_test_fixture_exit_no_target()
	_test_fixture_object_missing_file()
	_test_fixture_object_out_of_bounds()
	_test_fixture_object_bad_persistence()
	_test_fixture_npc_out_of_bounds()
	_test_fixture_collision_out_of_bounds()
	_test_fixture_env_missing_sheet()
	_test_fixture_env_tile_out_of_grid()
	_test_fixture_env_bad_palette()
	_test_fixture_floor_schema()
	_test_fixture_entry_unknown_spawn()
	_test_fixture_duplicate_spawn()
	_test_fixture_trigger_and_reward_errors()
	_test_fixture_registry_validator()
	_test_fixture_spawn_uses_domain_collider()
	_test_fixture_corrupt_png()
	_test_fixture_unplaced_floor_definition()
	_test_fixture_interaction_refs()
	_test_fixture_map_consistency()
	_test_fixture_interaction_types()
	_test_fixture_lines_null()
	_test_fixture_schedule_room_ref()
	_test_fixture_floor_field_types()
	_test_boundaries()
	_cleanup()
	print("\nFloor content tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _cleanup() -> void:
	_remove_dir_recursive(TEST_BASE)

func _remove_dir_recursive(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while not name.is_empty():
		var child := path.path_join(name)
		if dir.current_is_dir():
			_remove_dir_recursive(child)
		else:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(child))
		name = dir.get_next()
	dir.list_dir_end()

func _real_registry():
	var registry = ContentRegistry.new()
	var adapter = FloorContentAdapter.new()
	adapter.register(registry)
	return {"registry": registry, "adapter": adapter}

# --- Реальный контент ---------------------------------------------------------------

func _test_real_content() -> void:
	var ctx = _real_registry()
	var registry = ctx["registry"]
	var adapter = ctx["adapter"]
	_check(registry.load_manifest(), "real: manifest loads")
	# Этап 2B: в индексах добавлены floor_001 и env_tower_floor_001.
	_check(registry.list_ids("floors") == PackedStringArray(["camp_foothold", "floor_001", "tutorial_floor"]), "real: floors index lists camp_foothold, floor_001 and tutorial_floor (N3a)")
	_check(registry.list_ids("environments") == PackedStringArray(["env_camp_foothold", "env_tower_floor_001"]), "real: environments index lists both environments")
	var env_result: Dictionary = adapter.load_environment(registry, "env_camp_foothold")
	_check(bool(env_result.get("ok", false)), "real env: loads clean (%s)" % str(env_result.get("errors", [])))
	var env: Dictionary = env_result.get("model", {})
	_check(int(env.get("tile_size", 0)) == 16, "real env: tile_size 16")
	_check((env.get("tiles", {}) as Dictionary).size() == 16, "real env: 16 tiles defined")
	_check((env.get("tiles", {}) as Dictionary).has("grass") and (env.get("tiles", {}) as Dictionary).has("path") and (env.get("tiles", {}) as Dictionary).has("water"), "real env: core tiles present")
	_check(env.get("sheet_path", "") == "res://content/environments/env_camp_foothold/tileset.png", "real env: sheet path resolved")
	_check(env.get("sheet_size", Vector2i.ZERO) == Vector2i(128, 32), "real env: sheet 128x32 (8x2 tiles of 16)")
	# Этап 7a: 10 базовых спрайтов + 9 спрайтов пространственного хаба.
	_check((env.get("sprites", {}) as Dictionary).size() == 19, "real env: 19 sprites registered")
	for sprite_key in ["tree", "rock", "fence", "campfire", "tent", "gate", "notice_board", "signpost", "chest", "npc_gatekeeper", "summon_circle", "tavern", "merchant", "kitchen", "forge", "workshop", "infirmary", "lamp_post", "flag_pole"]:
		_check((env.get("sprites", {}) as Dictionary).has(sprite_key), "real env: sprite %s registered" % sprite_key)
	_check((env.get("palette", []) as Array).size() >= 10, "real env: palette colours present")
	var floor_result: Dictionary = adapter.load_floor(registry, "camp_foothold")
	_check(bool(floor_result.get("ok", false)), "real camp: floor loads clean (%s)" % _codes(floor_result.get("errors", [])))
	var model: Dictionary = floor_result.get("model", {})
	_check(model.get("floor_id", "") == "camp_foothold" and model.get("location_ref", "") == "floors/camp_foothold", "real camp: location ref")
	_check(model.get("kind", "") == "location" and model.get("type", "") == "camp", "real camp: kind location / type camp")
	_check(model.get("scene_path", "") == "res://scenes/world/camp_foothold.tscn", "real camp: scene path")
	_check(model.get("room_order", []) == ["room_camp_center", "room_gate_path", "room_tavern_market", "room_craft_row"], "real camp: four hub rooms in order (этап 7a)")
	var rooms: Dictionary = model.get("rooms", {})
	var center: Dictionary = rooms.get("room_camp_center", {})
	var gate_path: Dictionary = rooms.get("room_gate_path", {})
	_check(center.get("ref", "") == "floors/camp_foothold/rooms/room_camp_center", "real camp: center room ref")
	_check(gate_path.get("ref", "") == "floors/camp_foothold/rooms/room_gate_path", "real camp: gate room ref")
	_check(center.get("size", {}) == {"w": 46, "h": 28}, "real camp: center room 46x28 tiles")
	_check(center.get("bounds_px", Rect2()).size == Vector2(736, 448), "real camp: center bounds 736x448 px")
	_check(gate_path.get("bounds_px", Rect2()).size == Vector2(704, 416), "real camp: gate room bounds 704x416 px")
	_check((center.get("spawns", {}) as Dictionary).has("spawn_entry") and (center.get("spawns", {}) as Dictionary).has("spawn_from_gate"), "real camp: center spawns")
	_check(center.get("spawns", {})["spawn_entry"] == Vector2(368, 400), "real camp: spawn_entry at (368,400)")
	_check((center.get("solids", []) as Array).size() > 0, "real camp: collisions present")
	_check((center.get("props", []) as Array).size() >= 10, "real camp: props present")
	var center_object_ids: Array = []
	for item in (center.get("objects", []) as Array):
		center_object_ids.append(String((item as Dictionary).get("id", "")))
	center_object_ids.sort()
	_check(center_object_ids == ["object_campfire", "object_notice_board", "object_signpost", "object_summon_circle", "object_tent"], "real camp: center objects (%s)" % str(center_object_ids))
	var center_exits: Array = center.get("exits", [])
	_check(center_exits.size() == 3, "real camp: three exits in center (gate path, tavern, craft row)")
	if center_exits.size() == 3:
		var exit_north: Dictionary = center_exits[0]
		_check(exit_north.get("id", "") == "exit_north" and exit_north.get("to_room_id", "") == "room_gate_path" and exit_north.get("to_spawn_id", "") == "spawn_from_camp", "real camp: exit_north -> gate_path/spawn_from_camp")
		_check(exit_north.get("rect", Rect2()) == Rect2(336, 0, 64, 28), "real camp: exit_north rect")
		var exit_west: Dictionary = center_exits[1]
		_check(exit_west.get("id", "") == "exit_west" and exit_west.get("to_room_id", "") == "room_tavern_market" and exit_west.get("to_spawn_id", "") == "spawn_from_camp_center", "real camp: exit_west -> tavern_market")
		var exit_east: Dictionary = center_exits[2]
		_check(exit_east.get("id", "") == "exit_east" and exit_east.get("to_room_id", "") == "room_craft_row" and exit_east.get("to_spawn_id", "") == "spawn_from_camp_center", "real camp: exit_east -> craft_row")
	# Этап 7a: карта точек хаба (10 точек, по одной на hub_location_id) и покрытие.
	var hub_locations: Dictionary = model.get("hub_locations", {})
	_check(hub_locations.size() == 10, "real camp: 10 hub locations mapped (%d)" % hub_locations.size())
	_check(String((hub_locations.get("hub_summon_circle", {}) as Dictionary).get("object_id", "")) == "object_summon_circle", "real camp: hub_summon_circle -> object_summon_circle")
	_check(String((hub_locations.get("hub_tavern", {}) as Dictionary).get("room_id", "")) == "room_tavern_market", "real camp: hub_tavern in tavern_market room")
	_check(String((hub_locations.get("hub_forge", {}) as Dictionary).get("room_id", "")) == "room_craft_row", "real camp: hub_forge in craft_row room")
	_check(String((hub_locations.get("hub_tower_gate", {}) as Dictionary).get("object_id", "")) == "object_gate", "real camp: hub_tower_gate -> object_gate")
	_check(((model.get("rooms", {}) as Dictionary).get("room_craft_row", {}) as Dictionary).get("bounds_px", Rect2()).size == Vector2(768, 416), "real camp: craft row bounds 768x416 px")
	_check(((model.get("rooms", {}) as Dictionary).get("room_tavern_market", {}) as Dictionary).get("bounds_px", Rect2()).size == Vector2(640, 384), "real camp: tavern market bounds 640x384 px")
	var gate_object_ids: Array = []
	for item in (gate_path.get("objects", []) as Array):
		gate_object_ids.append(String((item as Dictionary).get("id", "")))
	_check(gate_object_ids == ["object_gate"], "real camp: gate object in gate_path")
	var gate_npc_ids: Array = []
	for item in (gate_path.get("npcs", []) as Array):
		gate_npc_ids.append(String((item as Dictionary).get("id", "")))
	_check(gate_npc_ids == ["npc_gatekeeper"], "real camp: gatekeeper npc in gate_path")
	var gate_exits: Array = gate_path.get("exits", [])
	_check(gate_exits.size() == 1 and String((gate_exits[0] as Dictionary).get("to_room_id", "")) == "room_camp_center" and String((gate_exits[0] as Dictionary).get("to_spawn_id", "")) == "spawn_from_gate", "real camp: exit_south returns to center spawn_from_gate")
	_check(center.get("layers", {}).get("ground", {}).get("fill", "") == "grass", "real camp: center ground fill grass")
	_check((env.get("tiles", {}) as Dictionary).has(String(center.get("layers", {}).get("ground", {}).get("fill", ""))), "real camp: fill tile exists in env")
	# Объекты и NPC: канонические persistence_id, реплики-заглушки, флаги.
	var objects: Dictionary = model.get("objects", {})
	var gate_def: Dictionary = objects.get("object_gate", {})
	_check(String(gate_def.get("persistence_id", "")) == "floors/camp_foothold/objects/object_gate", "real camp: gate persistence id")
	# Этап 2B: Врата ведут на этаж 1 (действие enter + travel_to), а не заглушка 2B.
	_check(String(gate_def.get("interaction", {}).get("action", "")) == "enter", "real camp: gate action enter")
	_check(String(gate_def.get("interaction", {}).get("travel_to", "")) == "floors/floor_001", "real camp: gate travels to floor_001")
	var gate_lines: Array = gate_def.get("interaction", {}).get("lines", [])
	_check(not gate_lines.is_empty() and String(gate_lines[gate_lines.size() - 1]).contains("Входной зал"), "real camp: gate lines mention entrance hall")
	var npcs: Dictionary = model.get("npcs", {})
	var gatekeeper: Dictionary = npcs.get("npc_gatekeeper", {})
	_check(String(gatekeeper.get("persistence_id", "")) == "floors/camp_foothold/npcs/npc_gatekeeper", "real camp: gatekeeper persistence id")
	_check(String(gatekeeper.get("name", "")) == "Бранн" and String(gatekeeper.get("title", "")) == "Смотритель у Врат", "real camp: gatekeeper name/title")
	_check((gatekeeper.get("interaction", {}).get("grants_flags", []) as Array).has("met_gatekeeper"), "real camp: gatekeeper grants met_gatekeeper flag")
	_check((gatekeeper.get("interaction", {}).get("lines", []) as Array).size() >= 1, "real camp: gatekeeper has stub lines")
	_check((gatekeeper.get("schedule", []) as Array).size() == 1, "real camp: gatekeeper schedule")
	# Домен принимает модель: спавн в проходимой зоне, позиция совпадает.
	var service = ExplorationService.new()
	_check(service.configure(model), "real camp: domain configures model")
	_check(service.position() == Vector2(368, 400), "real camp: domain spawns at spawn_entry")
	_check(service.current_room_id() == "room_camp_center", "real camp: domain initial room")
	_check(service.current_room_ref() == "floors/camp_foothold/rooms/room_camp_center", "real camp: domain initial room ref")

func _test_real_validation() -> void:
	var ctx = _real_registry()
	var registry = ctx["registry"]
	var adapter = ctx["adapter"]
	_check(registry.load_manifest(), "real validation: manifest")
	var all_errors: Array = registry.validate_all()
	_check(all_errors.is_empty(), "real validation: registry.validate_all clean (%s)" % _codes(all_errors))
	var world_errors: Array = adapter.validate_world(registry)
	_check(world_errors.is_empty(), "real validation: validate_world clean (%s)" % _codes(world_errors))
	# Неизвестная локация → структурированная ошибка unknown_ref.
	var missing: Dictionary = adapter.load_floor(registry, "no_such_floor")
	_check(not bool(missing.get("ok", true)) and _has_code(missing.get("errors", []), "unknown_ref"), "real validation: unknown floor -> unknown_ref")
	for raw_error in all_errors:
		if typeof(raw_error) == TYPE_DICTIONARY:
			var entry: Dictionary = raw_error
			for key in ["code", "kind", "id", "file", "field", "message", "hint"]:
				_check(entry.has(key), "real validation: error has key %s" % key)

# --- Фикстуры ------------------------------------------------------------------------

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
			"tiles": {
				"ground": {"col": 0, "row": 0},
				"wall": {"col": 1, "row": 0},
			},
		},
		"sprites": {
			"chest": "environments/env_test/sprites/chest.png",
			"npc": "environments/env_test/sprites/npc.png",
		},
		"palette": ["#112233", "#445566"],
		"collision_hints": ["wall"],
		"music_ref": null,
		"ambient_ref": null,
	}

func _fixture_floor() -> Dictionary:
	return {
		"schema_version": 1,
		"id": "floor_test",
		"kind": "tower_floor",
		"type": "tower_floor",
		"name": "Тестовый этаж",
		"description": "Фикстура этажа",
		"difficulty": {"tier": 1, "party_size_min": 1, "party_size_max": 5, "level_hint": [1, 2]},
		"links": {"parent_ref": null, "next_ref": null, "exits": []},
		"config": {"environment_ref": "environments/env_test", "theme": "test", "tile_size": 16, "scene": "res://scenes/world/camp_foothold.tscn", "music_ref": null, "battle_rules_ref": null},
		"rooms": ["floors/floor_test/rooms/room_a", "floors/floor_test/rooms/room_b"],
		"objects": ["floors/floor_test/objects/object_chest"],
		"npcs": ["floors/floor_test/npcs/npc_guide"],
		"encounters": ["floors/floor_test/encounters/encounter_1"],
		"rewards": ["floors/floor_test/rewards/reward_1"],
		"entry_point": {"room_ref": "floors/floor_test/rooms/room_a", "spawn_id": "spawn_a"},
		"content_notes": "fixture",
	}

func _fixture_room_a() -> Dictionary:
	return {
		"schema_version": 1,
		"id": "room_a",
		"floor_id": "floor_test",
		"title": "Комната A",
		"kind": "room",
		"size": {"w": 10, "h": 8},
		"layers": {
			"ground": {"fill": "ground", "patches": [{"tile": "wall", "rect": {"x": 0, "y": 0, "w": 1, "h": 8}}]},
			"decor": {"tiles": []},
		},
		"collisions": [{"x": 4, "y": 0, "w": 1, "h": 3}, {"x": 6, "y": 3, "w": 1, "h": 2}],
		"spawns": [
			{"id": "spawn_a", "x": 32, "y": 96},
			{"id": "spawn_back", "x": 32, "y": 112},
			{"id": "spawn_bottom_edge", "x": 32, "y": 128},
			{"id": "spawn_above_wall", "x": 104, "y": 44},
		],
		"objects": [{"ref": "floors/floor_test/objects/object_chest", "position": {"x": 64, "y": 96}}],
		"npcs": [{"ref": "floors/floor_test/npcs/npc_guide", "position": {"x": 110, "y": 100}}],
		"props": [{"sprite": "chest", "x": 140, "y": 120}],
		"exits": [{"id": "exit_to_b", "kind": "zone", "rect": {"x": 144, "y": 72, "w": 16, "h": 40}, "to_room_ref": "floors/floor_test/rooms/room_b", "to_spawn_id": "spawn_b", "to_floor_ref": null, "requires": {}, "blocked_message": ""}],
		"triggers": [{"id": "trigger_1", "kind": "encounter", "rect": {"x": 80, "y": 64, "w": 16, "h": 16}, "ref": "floors/floor_test/encounters/encounter_1", "once": true}],
	}

func _fixture_room_b() -> Dictionary:
	return {
		"schema_version": 1,
		"id": "room_b",
		"floor_id": "floor_test",
		"title": "Комната B",
		"kind": "room",
		"size": {"w": 8, "h": 6},
		"layers": {"ground": {"fill": "ground", "patches": []}, "decor": {"tiles": []}},
		"collisions": [],
		"spawns": [{"id": "spawn_b", "x": 48, "y": 72}],
		"objects": [],
		"npcs": [],
		"props": [],
		"exits": [{"id": "exit_to_a", "kind": "zone", "rect": {"x": 0, "y": 40, "w": 16, "h": 40}, "to_room_ref": "floors/floor_test/rooms/room_a", "to_spawn_id": "spawn_back", "to_floor_ref": null, "requires": {}, "blocked_message": ""}],
		"triggers": [],
	}

func _fixture_chest() -> Dictionary:
	return {
		"schema_version": 1,
		"id": "object_chest",
		"type": "chest",
		"name": "Сундук",
		"description": "Тестовый сундук",
		"sprite_key": "chest",
		"persistence_id": "floors/floor_test/objects/object_chest",
		"interaction": {
			"prompt": "Открыть сундук",
			"action": "open",
			"requires": {},
			"consumes": false,
			"grants": {"flags": ["opened_chest"]},
			"lines": ["Сундук открыт."],
			"repeat_lines": ["Сундук пуст."],
			"starts_dialogue_ref": null,
			"opens_room_ref": null,
			"starts_encounter_ref": null,
		},
		"state": {"initial": "closed"},
	}

func _fixture_npc() -> Dictionary:
	return {
		"schema_version": 1,
		"id": "npc_guide",
		"name": "Проводник",
		"title": "Тестовый NPC",
		"kind": "npc",
		"description": "Фикстура NPC",
		"sprite_key": "npc",
		"persistence_id": "floors/floor_test/npcs/npc_guide",
		"interaction": {
			"prompt": "Поговорить",
			"action": "talk",
			"requires": {},
			"consumes": false,
			"grants": {"flags": ["met_guide"]},
			"lines": ["Привет."],
			"repeat_lines": [],
			"starts_dialogue_ref": null,
			"opens_room_ref": null,
			"starts_encounter_ref": null,
		},
		"schedule": [{"phase": "any", "room_ref": "floors/floor_test/rooms/room_a", "activity": "idle"}],
		"behavior": {"mode": "idle", "wander": false},
	}

func _fixture_encounter() -> Dictionary:
	return {
		"schema_version": 1,
		"id": "encounter_1",
		"title": "Тестовая встреча",
		"trigger": {"kind": "on_enter"},
		"once": true,
		"waves": [{"entries": [{"creature_ref": "creatures/test_slime", "count": 1}]}],
		"battle": {"arena_ref": null, "music_ref": null, "escape_allowed": true},
		"on_victory": {"flags": ["cleared_encounter_1"]},
		"on_defeat": {},
		"seed_salt": "test",
	}

func _fixture_reward() -> Dictionary:
	return {
		"schema_version": 1,
		"id": "reward_1",
		"title": "Награда",
		"kind": "chest",
		"entries": [{"gold": 10}],
		"once": true,
		"conditions": [],
		"on_grant": {"flags": ["got_reward_1"]},
	}

func _write_json(path: String, data: Variant) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data, "  "))
	file.close()

func _write_png(path: String, width: int, height: int, color: Color = Color(0.2, 0.6, 0.3, 1.0)) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var image := Image.create(width, height, false, Image.FORMAT_RGBA8)
	image.fill(color)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(image.save_png_to_buffer())
	file.close()

## Строит чистую фикстуру; mutator(base) может изменить файлы после записи.
func _write_fixture(mutator: Callable = Callable()) -> String:
	_remove_dir_recursive(TEST_BASE)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_BASE))
	_write_json(TEST_BASE.path_join("manifest.json"), {
		"schema_version": 1,
		"content_version": "9.9.9",
		"kinds": ["floors", "environments"],
		"packs": [],
	})
	_write_json(TEST_BASE.path_join("environments/index.json"), {"schema_version": 1, "kind": "environments", "entries": [{"id": "env_test", "path": "environments/env_test.json"}]})
	_write_json(TEST_BASE.path_join("environments/env_test.json"), _fixture_env())
	_write_png(TEST_BASE.path_join("environments/env_test/tileset.png"), 32, 16)
	_write_png(TEST_BASE.path_join("environments/env_test/sprites/chest.png"), 16, 16)
	_write_png(TEST_BASE.path_join("environments/env_test/sprites/npc.png"), 16, 24)
	_write_json(TEST_BASE.path_join("floors/index.json"), {"schema_version": 1, "kind": "floors", "entries": [{"id": "floor_test", "path": "floors/floor_test/floor.json"}]})
	_write_json(TEST_BASE.path_join("floors/floor_test/floor.json"), _fixture_floor())
	_write_json(TEST_BASE.path_join("floors/floor_test/map/map.json"), {
		"schema_version": 1,
		"floor_id": "floor_test",
		"tile_size": 16,
		"tileset_ref": "environments/env_test",
		"rooms": ["floors/floor_test/rooms/room_a", "floors/floor_test/rooms/room_b"],
		"entry": {"room_ref": "floors/floor_test/rooms/room_a", "spawn_id": "spawn_a"},
	})
	_write_json(TEST_BASE.path_join("floors/floor_test/rooms/room_a.json"), _fixture_room_a())
	_write_json(TEST_BASE.path_join("floors/floor_test/rooms/room_b.json"), _fixture_room_b())
	_write_json(TEST_BASE.path_join("floors/floor_test/objects/object_chest.json"), _fixture_chest())
	_write_json(TEST_BASE.path_join("floors/floor_test/npcs/npc_guide.json"), _fixture_npc())
	_write_json(TEST_BASE.path_join("floors/floor_test/encounters/encounter_1.json"), _fixture_encounter())
	_write_json(TEST_BASE.path_join("floors/floor_test/rewards/reward_1.json"), _fixture_reward())
	# Этап 2B: encounter.creature_ref проверяется на существование файла и членство в индексе creatures.
	_write_json(TEST_BASE.path_join("creatures/test_slime/creature.json"), {"schema_version": 1, "id": "test_slime"})
	_write_json(TEST_BASE.path_join("creatures/index.json"), {"schema_version": 1, "kind": "creatures", "entries": [{"id": "test_slime", "path": "creatures/test_slime/creature.json"}]})
	if mutator.is_valid():
		mutator.call(TEST_BASE)
	return TEST_BASE

func _load_errors(base: String, floor_id: String = "floor_test") -> Array:
	var registry = ContentRegistry.new()
	registry.configure(base, {})
	var adapter = FloorContentAdapter.new()
	adapter.register(registry)
	if not registry.load_manifest():
		return registry.errors().duplicate(true)
	var result: Dictionary = adapter.load_floor(registry, floor_id)
	return result.get("errors", [])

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

func _test_fixture_positive() -> void:
	var base := _write_fixture()
	var registry = ContentRegistry.new()
	registry.configure(base, {})
	var adapter = FloorContentAdapter.new()
	adapter.register(registry)
	_check(registry.load_manifest(), "fixture: manifest loads")
	var all_errors: Array = registry.validate_all()
	_check(all_errors.is_empty(), "fixture: registry.validate_all clean (%s)" % _codes(all_errors))
	var world_errors: Array = adapter.validate_world(registry)
	_check(world_errors.is_empty(), "fixture: validate_world clean (%s)" % _codes(world_errors))
	var result: Dictionary = adapter.load_floor(registry, "floor_test")
	_check(bool(result.get("ok", false)), "fixture: floor loads (%s)" % _codes(result.get("errors", [])))
	var model: Dictionary = result.get("model", {})
	_check((model.get("rooms", {}) as Dictionary).size() == 2, "fixture: two rooms")
	_check((model.get("encounters", {}) as Dictionary).has("encounter_1"), "fixture: encounter loaded")
	_check((model.get("rewards", {}) as Dictionary).has("reward_1"), "fixture: reward loaded")
	_check((model.get("npcs", {}) as Dictionary).has("npc_guide"), "fixture: npc loaded")
	_check((model.get("objects", {}) as Dictionary).has("object_chest"), "fixture: object loaded")
	var service = ExplorationService.new()
	_check(service.configure(model), "fixture: domain configures")
	_check(service.position() == Vector2(32, 96), "fixture: domain spawns at spawn_a")
	# Проход в комнату B через зону перехода.
	var target: Vector2 = Vector2(140, 96)
	_check(service.restore_position("room_a", target, "right"), "fixture: teleport near exit")
	var step: Dictionary = service.step({"dx": 1.0, "dy": 0.0, "dt": 0.2})
	var transition: Dictionary = step.get("transition", {})
	_check(not transition.is_empty() and bool(transition.get("ok", false)), "fixture: exit zone triggers transition")
	_check(service.current_room_id() == "room_b" and service.position() == Vector2(48, 72), "fixture: transition lands on spawn_b")

func _test_fixture_missing_room() -> void:
	var base := _write_fixture(func(b: String) -> void:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(b.path_join("floors/floor_test/rooms/room_b.json")))
	)
	_check(_has_code(_load_errors(base), "file_not_found"), "missing room file -> file_not_found")

func _test_fixture_spawn_blocked() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var room := _fixture_room_a()
		room["spawns"] = [{"id": "spawn_a", "x": 72, "y": 40}]
		_write_json(b.path_join("floors/floor_test/rooms/room_a.json"), room)
	)
	_check(_has_code(_load_errors(base), "spawn_blocked"), "spawn inside collision -> spawn_blocked")

func _test_fixture_spawn_out_of_bounds() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var room := _fixture_room_b()
		room["spawns"] = [{"id": "spawn_b", "x": 500, "y": 72}]
		_write_json(b.path_join("floors/floor_test/rooms/room_b.json"), room)
	)
	_check(_has_code(_load_errors(base), "out_of_bounds"), "spawn out of bounds -> out_of_bounds")

func _test_fixture_unknown_tile() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var room := _fixture_room_a()
		room["layers"]["ground"]["fill"] = "lava"
		_write_json(b.path_join("floors/floor_test/rooms/room_a.json"), room)
	)
	_check(_has_code(_load_errors(base), "unknown_tile"), "unknown ground tile -> unknown_tile")

func _test_fixture_exit_unknown_room() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var room := _fixture_room_a()
		room["exits"][0]["to_room_ref"] = "floors/floor_test/rooms/room_ghost"
		_write_json(b.path_join("floors/floor_test/rooms/room_a.json"), room)
	)
	_check(_has_code(_load_errors(base), "unknown_ref"), "exit to unknown room -> unknown_ref")

func _test_fixture_exit_unknown_spawn() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var room := _fixture_room_a()
		room["exits"][0]["to_spawn_id"] = "spawn_ghost"
		_write_json(b.path_join("floors/floor_test/rooms/room_a.json"), room)
	)
	_check(_has_code(_load_errors(base), "unknown_spawn"), "exit to unknown spawn -> unknown_spawn")

func _test_fixture_exit_no_target() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var room := _fixture_room_a()
		room["exits"][0]["to_room_ref"] = null
		room["exits"][0]["to_floor_ref"] = null
		_write_json(b.path_join("floors/floor_test/rooms/room_a.json"), room)
	)
	_check(_has_code(_load_errors(base), "bad_ref"), "exit without target -> bad_ref")

func _test_fixture_object_missing_file() -> void:
	var base := _write_fixture(func(b: String) -> void:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(b.path_join("floors/floor_test/objects/object_chest.json")))
	)
	_check(_has_code(_load_errors(base), "file_not_found"), "missing object file -> file_not_found")

func _test_fixture_object_out_of_bounds() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var room := _fixture_room_a()
		room["objects"][0]["position"] = {"x": 900, "y": 96}
		_write_json(b.path_join("floors/floor_test/rooms/room_a.json"), room)
	)
	_check(_has_code(_load_errors(base), "out_of_bounds"), "object out of bounds -> out_of_bounds")

func _test_fixture_object_bad_persistence() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var chest := _fixture_chest()
		chest["persistence_id"] = "floors/other/objects/object_chest"
		_write_json(b.path_join("floors/floor_test/objects/object_chest.json"), chest)
	)
	_check(_has_code(_load_errors(base), "bad_persistence_id"), "bad persistence_id -> bad_persistence_id")

func _test_fixture_npc_out_of_bounds() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var room := _fixture_room_a()
		room["npcs"][0]["position"] = {"x": -5, "y": 100}
		_write_json(b.path_join("floors/floor_test/rooms/room_a.json"), room)
	)
	_check(_has_code(_load_errors(base), "out_of_bounds"), "npc out of bounds -> out_of_bounds")

func _test_fixture_collision_out_of_bounds() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var room := _fixture_room_a()
		room["collisions"] = [{"x": 8, "y": 0, "w": 5, "h": 3}]
		_write_json(b.path_join("floors/floor_test/rooms/room_a.json"), room)
	)
	_check(_has_code(_load_errors(base), "out_of_bounds"), "collision beyond room -> out_of_bounds")

func _test_fixture_env_missing_sheet() -> void:
	var base := _write_fixture(func(b: String) -> void:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(b.path_join("environments/env_test/tileset.png")))
	)
	_check(_has_code(_load_errors(base), "file_not_found"), "missing tileset PNG -> file_not_found")

func _test_fixture_env_tile_out_of_grid() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var env := _fixture_env()
		env["tileset"]["tiles"]["ghost"] = {"col": 9, "row": 0}
		_write_json(b.path_join("environments/env_test.json"), env)
	)
	_check(_has_code(_load_errors(base), "out_of_bounds"), "tile outside atlas grid -> out_of_bounds")

func _test_fixture_env_bad_palette() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var env := _fixture_env()
		env["palette"] = ["green"]
		_write_json(b.path_join("environments/env_test.json"), env)
	)
	_check(_has_code(_load_errors(base), "bad_value"), "bad palette colour -> bad_value")

func _test_fixture_floor_schema() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var floor_data := _fixture_floor()
		floor_data["schema_version"] = 99
		_write_json(b.path_join("floors/floor_test/floor.json"), floor_data)
	)
	var errors := _load_errors(base)
	_check(_has_code(errors, "schema_version_unsupported"), "future schema_version -> unsupported")

func _test_fixture_entry_unknown_spawn() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var floor_data := _fixture_floor()
		floor_data["entry_point"]["spawn_id"] = "spawn_ghost"
		_write_json(b.path_join("floors/floor_test/floor.json"), floor_data)
	)
	_check(_has_code(_load_errors(base), "unknown_spawn"), "entry_point unknown spawn -> unknown_spawn")

func _test_fixture_duplicate_spawn() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var room := _fixture_room_a()
		room["spawns"].append({"id": "spawn_a", "x": 40, "y": 96})
		_write_json(b.path_join("floors/floor_test/rooms/room_a.json"), room)
	)
	_check(_has_code(_load_errors(base), "duplicate_id"), "duplicate spawn id -> duplicate_id")

func _test_fixture_trigger_and_reward_errors() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var room := _fixture_room_a()
		room["triggers"][0]["ref"] = "floors/floor_test/encounters/encounter_ghost"
		_write_json(b.path_join("floors/floor_test/rooms/room_a.json"), room)
	)
	_check(_has_code(_load_errors(base), "file_not_found"), "trigger missing encounter -> file_not_found")
	var base2 := _write_fixture(func(b: String) -> void:
		var reward := _fixture_reward()
		reward["kind"] = "bogus"
		_write_json(b.path_join("floors/floor_test/rewards/reward_1.json"), reward)
	)
	_check(_has_code(_load_errors(base2), "bad_type"), "bad reward kind -> bad_type")

func _test_fixture_registry_validator() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var room := _fixture_room_b()
		room["spawns"] = [{"id": "spawn_b", "x": 50, "y": 20}]
		room["collisions"] = [{"x": 2, "y": 0, "w": 2, "h": 2}]
		_write_json(b.path_join("floors/floor_test/rooms/room_b.json"), room)
	)
	var registry = ContentRegistry.new()
	registry.configure(base, {})
	var adapter = FloorContentAdapter.new()
	adapter.register(registry)
	_check(registry.load_manifest(), "validator: manifest")
	var errors: Array = registry.validate_all()
	_check(_has_code(errors, "spawn_blocked"), "validator: validate_all reports spawn_blocked")
	for raw in errors:
		if typeof(raw) == TYPE_DICTIONARY and String((raw as Dictionary).get("code", "")) == "spawn_blocked":
			var entry: Dictionary = raw
			for key in ["code", "kind", "id", "file", "field", "message", "hint"]:
				_check(entry.has(key), "validator: structured error key %s" % key)
			_check(String(entry.get("hint", "")) != "", "validator: spawn_blocked has hint")
			break

func _test_fixture_spawn_uses_domain_collider() -> void:
	# M-1: коллайдер спавна = доменный Rect2(x-6, y-10, 12, 10); спавн у нижней
	# границы и непосредственно над твёрдым тайлом под ногами допустим.
	var base := _write_fixture()
	var errors := _load_errors(base)
	_check(errors.is_empty(), "spawn collider: bottom-edge and above-wall spawns accepted (%s)" % _codes(errors))
	var registry = ContentRegistry.new()
	registry.configure(base, {})
	var adapter = FloorContentAdapter.new()
	adapter.register(registry)
	registry.load_manifest()
	var result: Dictionary = adapter.load_floor(registry, "floor_test")
	var model: Dictionary = result.get("model", {})
	var room_a: Dictionary = (model.get("rooms", {}) as Dictionary).get("room_a", {})
	_check((room_a.get("spawns", {}) as Dictionary).get("spawn_bottom_edge", Vector2.ZERO) == Vector2(32, 128), "spawn collider: bottom-edge spawn loaded")
	_check((room_a.get("spawns", {}) as Dictionary).get("spawn_above_wall", Vector2.ZERO) == Vector2(104, 44), "spawn collider: above-wall spawn loaded")
	# Спавн, реально пересекающий стену под ногами (y=51 -> коллайдер 41..51 задевает стену с 48), отклоняется.
	_remove_dir_recursive(TEST_BASE)
	_write_fixture(func(b: String) -> void:
		var room := _fixture_room_a()
		room["spawns"].append({"id": "spawn_clip", "x": 104, "y": 52})
		_write_json(b.path_join("floors/floor_test/rooms/room_a.json"), room)
	)
	_check(_has_code(_load_errors(TEST_BASE), "spawn_blocked"), "spawn collider: spawn overlapping wall below feet -> spawn_blocked")

func _test_fixture_corrupt_png() -> void:
	# Валидатор полностью декодирует PNG (CRC/IDAT), а не только сигнатуру/IHDR.
	var base := _write_fixture(func(b: String) -> void:
		var path := b.path_join("environments/env_test/tileset.png")
		var bytes := PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82])
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_buffer(bytes)
		file.close()
	)
	var errors := _load_errors(base)
	_check(_has_code(errors, "bad_asset"), "png: corrupt PNG rejected with bad_asset (%s)" % _codes(errors))

func _test_fixture_unplaced_floor_definition() -> void:
	# M-4: определение из floor.objects/floor.npcs валидируется, даже если не размещено в комнате.
	var base := _write_fixture(func(b: String) -> void:
		var room := _fixture_room_a()
		room["objects"] = []
		_write_json(b.path_join("floors/floor_test/rooms/room_a.json"), room)
		var chest := _fixture_chest()
		chest["persistence_id"] = "floors/other/objects/object_chest"
		_write_json(b.path_join("floors/floor_test/objects/object_chest.json"), chest)
	)
	_check(_has_code(_load_errors(base), "bad_persistence_id"), "floor defs: unplaced object definition validated")
	var base2 := _write_fixture(func(b: String) -> void:
		var room := _fixture_room_a()
		room["npcs"] = []
		_write_json(b.path_join("floors/floor_test/rooms/room_a.json"), room)
		var npc := _fixture_npc()
		npc["kind"] = "boss"
		_write_json(b.path_join("floors/floor_test/npcs/npc_guide.json"), npc)
	)
	_check(_has_code(_load_errors(base2), "bad_type"), "floor defs: unplaced npc definition validated")

func _test_fixture_interaction_refs() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var chest := _fixture_chest()
		chest["interaction"]["opens_room_ref"] = "floors/floor_test/rooms/room_ghost"
		_write_json(b.path_join("floors/floor_test/objects/object_chest.json"), chest)
	)
	_check(_has_code(_load_errors(base), "unknown_ref"), "interaction: opens_room_ref to unknown room -> unknown_ref")
	var base2 := _write_fixture(func(b: String) -> void:
		var chest := _fixture_chest()
		chest["interaction"]["starts_dialogue_ref"] = "floors/floor_test/dialogue/missing_scene"
		_write_json(b.path_join("floors/floor_test/objects/object_chest.json"), chest)
	)
	_check(_has_code(_load_errors(base2), "file_not_found"), "interaction: missing dialogue file -> file_not_found")

func _test_fixture_map_consistency() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var map_data := {
			"schema_version": 1,
			"floor_id": "floor_test",
			"tile_size": 16,
			"tileset_ref": "environments/env_test",
			"rooms": ["floors/floor_test/rooms/room_a"],
			"entry": {"room_ref": "floors/floor_test/rooms/room_a", "spawn_id": "spawn_a"},
		}
		_write_json(b.path_join("floors/floor_test/map/map.json"), map_data)
	)
	_check(_has_code(_load_errors(base), "unknown_ref"), "map: room missing from map.rooms -> unknown_ref")
	var base2 := _write_fixture(func(b: String) -> void:
		var map_data := {
			"schema_version": 1,
			"floor_id": "floor_test",
			"tile_size": 16,
			"tileset_ref": "environments/env_test",
			"rooms": ["floors/floor_test/rooms/room_a", "floors/floor_test/rooms/room_b"],
			"entry": {"room_ref": "floors/floor_test/rooms/room_a", "spawn_id": "spawn_ghost"},
		}
		_write_json(b.path_join("floors/floor_test/map/map.json"), map_data)
	)
	_check(_has_code(_load_errors(base2), "bad_ref"), "map: entry mismatch with floor.entry_point -> bad_ref")

func _test_fixture_interaction_types() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var chest := _fixture_chest()
		chest["interaction"]["requires"] = []
		_write_json(b.path_join("floors/floor_test/objects/object_chest.json"), chest)
	)
	_check(_has_code(_load_errors(base), "bad_type"), "types: requires array -> bad_type")
	var base2 := _write_fixture(func(b: String) -> void:
		var chest := _fixture_chest()
		chest["interaction"]["grants"] = {"flags": [123]}
		_write_json(b.path_join("floors/floor_test/objects/object_chest.json"), chest)
	)
	_check(_has_code(_load_errors(base2), "bad_value"), "types: non-string flag -> bad_value")
	var base3 := _write_fixture(func(b: String) -> void:
		var chest := _fixture_chest()
		chest["interaction"]["lines"] = "single string"
		_write_json(b.path_join("floors/floor_test/objects/object_chest.json"), chest)
	)
	_check(_has_code(_load_errors(base3), "bad_type"), "types: lines string -> bad_type")

func _test_fixture_lines_null() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var chest := _fixture_chest()
		chest["interaction"]["lines"] = null
		_write_json(b.path_join("floors/floor_test/objects/object_chest.json"), chest)
	)
	_check(_has_code(_load_errors(base), "missing_field"), "types: lines null rejected as missing_field")

func _test_fixture_schedule_room_ref() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var npc := _fixture_npc()
		npc["schedule"] = [{"phase": "any", "room_ref": "floors/floor_test/rooms/room_ghost", "activity": "idle"}]
		_write_json(b.path_join("floors/floor_test/npcs/npc_guide.json"), npc)
	)
	_check(_has_code(_load_errors(base), "unknown_ref"), "schedule: unknown room_ref -> unknown_ref")

func _test_fixture_floor_field_types() -> void:
	var base := _write_fixture(func(b: String) -> void:
		var floor_data := _fixture_floor()
		floor_data["config"] = []
		_write_json(b.path_join("floors/floor_test/floor.json"), floor_data)
	)
	_check(_has_code(_load_errors(base), "bad_type"), "floor types: config array -> bad_type")
	var base2 := _write_fixture(func(b: String) -> void:
		var floor_data := _fixture_floor()
		floor_data["links"] = "bad"
		_write_json(b.path_join("floors/floor_test/floor.json"), floor_data)
	)
	_check(_has_code(_load_errors(base2), "bad_type"), "floor types: links string -> bad_type")
	var base3 := _write_fixture(func(b: String) -> void:
		var floor_data := _fixture_floor()
		floor_data["entry_point"] = []
		_write_json(b.path_join("floors/floor_test/floor.json"), floor_data)
	)
	_check(_has_code(_load_errors(base3), "bad_type"), "floor types: entry_point array -> bad_type")

func _test_boundaries() -> void:
	for path in ["res://scripts/infrastructure/content/floor_content_loader.gd", "res://scripts/infrastructure/content/floor_content_adapter.gd"]:
		var source := FileAccess.get_file_as_string(path)
		_check(not source.is_empty(), "boundary: %s readable" % path)
		_check(source.contains("extends RefCounted"), "boundary: %s is RefCounted" % path)
	var loader_source := FileAccess.get_file_as_string("res://scripts/infrastructure/content/floor_content_loader.gd")
	for forbidden in ["GameSession", "TileMapLayer", "Camera2D", "CharacterBody2D", "get_tree", "OS.get_name"]:
		_check(not loader_source.contains(forbidden), "boundary: loader independent from %s" % forbidden)
