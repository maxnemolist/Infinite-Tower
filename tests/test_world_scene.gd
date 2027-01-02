extends SceneTree
## Этап 2A: сцена мира scenes/world/camp_foothold.tscn — сборка из данных
## (TileMapLayer/TileSet, Camera2D limits, CharacterBody2D ведущего с authored
## спрайтами Магнуса idle/walk 48×48 anchor (24,46), Y-sort, StaticBody2D,
## Area2D-зоны), синхронизация с доменом Exploration через PlayerController,
## смена анимации idle/walk, коллизии, переход между комнатами.

const ContentRegistry = preload("res://scripts/infrastructure/content/content_registry.gd")
const FloorContentAdapter = preload("res://scripts/infrastructure/content/floor_content_adapter.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const AssetLibrary = preload("res://scripts/presentation/ui/asset_library.gd")
const ExplorationService = preload("res://scripts/domain/exploration/exploration_service.gd")
const PlayerController = preload("res://scripts/presentation/world/player_controller.gd")
const InputAdapter = preload("res://scripts/input/input_adapter.gd")

const SCENE_PATH := "res://scenes/world/camp_foothold.tscn"
const DT := 1.0 / 60.0

var _passed := 0
var _failed := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await _test_scene_build_and_structure()
	await _test_player_movement_and_animation()
	await _test_collision_sync()
	await _test_room_transition()
	await _test_legacy_fallback_and_reconfigure()
	_test_boundaries()
	print("\nWorld scene tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _load_context() -> Dictionary:
	var registry = ContentRegistry.new()
	var adapter = FloorContentAdapter.new()
	adapter.register(registry)
	registry.load_manifest()
	var result: Dictionary = adapter.load_floor(registry, "camp_foothold")
	var entity: Dictionary = registry.get_entity("heroes", "magnus")
	var loader = HeroContentLoader.new()
	var view: Dictionary = loader.build_authored_hero_view(entity, String(registry.base_dir))
	return {
		"model": result.get("model", {}),
		"assets": AssetLibrary.new(),
		"hero_view": view,
	}

func _spawn_scene(context: Dictionary) -> Dictionary:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(640, 360)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	root.add_child(viewport)
	await process_frame
	var packed: PackedScene = load(SCENE_PATH)
	var scene: Node2D = packed.instantiate()
	scene.configure({
		"model": context["model"],
		"assets": context["assets"],
		"hero_view": context["hero_view"],
		"hero_id": "magnus",
		"hero_name": "Магнус",
	})
	viewport.add_child(scene)
	await process_frame
	await process_frame
	return {"viewport": viewport, "scene": scene}

func _free_spawn(spawned: Dictionary) -> void:
	var viewport: SubViewport = spawned["viewport"]
	var scene: Node = spawned["scene"]
	if is_instance_valid(scene) and scene.get_parent() != null:
		scene.get_parent().remove_child(scene)
	if is_instance_valid(scene):
		scene.free()
	if is_instance_valid(viewport):
		viewport.queue_free()
	await process_frame

func _test_scene_build_and_structure() -> void:
	var context := _load_context()
	_check(not (context["model"] as Dictionary).is_empty(), "context: camp model loaded")
	_check(bool((context["hero_view"] as Dictionary).get("available", false)), "context: authored Magnus view available")
	var spawned := await _spawn_scene(context)
	var scene: Node2D = spawned["scene"]
	_check(scene is Node2D and scene.has_method("apply_room"), "scene: Node2D root with world script")
	_check(ResourceLoader.exists(SCENE_PATH), "scene: resource exists at %s" % SCENE_PATH)
	# Тайлы.
	var ground: TileMapLayer = scene.ground_layer()
	var decor: TileMapLayer = scene.decor_layer()
	_check(ground != null and ground.tile_set != null, "scene: ground TileMapLayer has TileSet")
	_check(ground.tile_set.tile_size == Vector2i(16, 16), "scene: tile size 16")
	_check(ground.tile_set.get_source_count() == 1, "scene: one atlas source")
	var used: Array = ground.get_used_cells()
	_check(used.size() == 46 * 28, "scene: ground fully filled 46x28 (%d cells)" % used.size())
	_check(ground.get_cell_atlas_coords(Vector2i(23, 25)) == Vector2i(2, 0), "scene: path tile at (23,25)")
	_check(ground.get_cell_atlas_coords(Vector2i(30, 25)) == Vector2i(0, 0), "scene: grass fill tile at (30,25)")
	_check(ground.get_cell_atlas_coords(Vector2i(0, 0)) == Vector2i(0, 1), "scene: dark grass patch at (0,0)")
	_check(decor != null and decor.get_used_cells().size() > 0, "scene: decor layer populated")
	_check(ground.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST and decor.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST, "scene: tile layers nearest filter")
	# Сущности и Y-sort.
	var entities: Node2D = scene.entities_root()
	_check(entities != null and entities.y_sort_enabled, "scene: Entities y_sort enabled")
	_check(scene.props_root() != null and scene.props_root().y_sort_enabled, "scene: Props y_sort enabled")
	_check(scene.interactables_root() != null and scene.interactables_root().y_sort_enabled, "scene: Interactables y_sort enabled")
	var center_room: Dictionary = ((context["model"] as Dictionary).get("rooms", {}) as Dictionary)["room_camp_center"]
	_check(scene.props_root().get_child_count() == (center_room.get("props", []) as Array).size(), "scene: all props built (%d)" % scene.props_root().get_child_count())
	for prop in scene.props_root().get_children():
		_check(prop is Sprite2D and (prop as Sprite2D).texture != null, "scene: prop has texture (%s)" % prop.name)
	_check(scene.interactable_ids() == ["object_campfire", "object_notice_board", "object_signpost", "object_summon_circle", "object_tent"], "scene: interactable ids (%s)" % str(scene.interactable_ids()))
	_check(scene.interactable_area_count() == 5, "scene: 5 interactable Area2D zones (этап 7a: + Круг Призыва)")
	for holder in scene.interactables_root().get_children():
		_check(String(holder.get_meta("persistence_id", "")) != "", "scene: holder persistence meta")
		var has_area := false
		var has_sprite := false
		for child in holder.get_children():
			if child is Area2D:
				has_area = true
			if child is Sprite2D and (child as Sprite2D).texture != null:
				has_sprite = true
		_check(has_area and has_sprite, "scene: interactable %s has sprite and Area2D" % holder.name)
	# Коллизии-стены.
	var walls: StaticBody2D = scene.walls_body()
	_check(walls != null and walls.get_child_count() == (center_room.get("solids", []) as Array).size(), "scene: StaticBody2D wall shapes match solids (%d)" % (walls.get_child_count() if walls != null else -1))
	for child in walls.get_children():
		_check(child is CollisionShape2D and (child as CollisionShape2D).shape is RectangleShape2D, "scene: wall collider is rectangle shape")
	# Зоны переходов.
	_check(scene.zone_area_count() == 3, "scene: three exit zones in camp center (этап 7a)")
	_check(scene.zones_root().get_child_count() == 3 and String(scene.zones_root().get_child(0).get_meta("exit_id", "")) == "exit_north" and String(scene.zones_root().get_child(1).get_meta("exit_id", "")) == "exit_west" and String(scene.zones_root().get_child(2).get_meta("exit_id", "")) == "exit_east", "scene: exit zones meta (north/west/east)")
	# Камера.
	var camera: Camera2D = scene.camera_node()
	_check(camera != null, "scene: Camera2D exists")
	_check(camera.limit_left == 0 and camera.limit_top == 0 and camera.limit_right == 736 and camera.limit_bottom == 448, "scene: camera limits = room bounds 736x448")
	_check(not camera.position_smoothing_enabled, "scene: camera smoothing disabled (deterministic)")
	_check(camera.zoom == Vector2.ONE, "scene: camera zoom 1 (pixel-perfect world)")
	_check(camera.position == Vector2(368, 268), "scene: camera clamped at spawn (368,268), got %s" % str(camera.position))
	# Ведущий герой.
	var body: CharacterBody2D = scene.player_body()
	_check(body != null and body.position == Vector2(368, 400), "scene: player body at spawn (368,400)")
	var shape_node: CollisionShape2D = scene.player_collision_shape()
	_check(shape_node != null and shape_node.shape is RectangleShape2D and (shape_node.shape as RectangleShape2D).size == Vector2(12, 10), "scene: player collider 12x10")
	var sprite: AnimatedSprite2D = scene.animated_sprite()
	_check(sprite != null, "scene: AnimatedSprite2D exists")
	_check(scene.has_authored_sprite(), "scene: player uses authored Magnus frames (not placeholder)")
	_check(sprite.sprite_frames.has_animation("idle") and sprite.sprite_frames.get_frame_count("idle") == 4, "scene: idle has 4 frames")
	_check(sprite.sprite_frames.has_animation("walk") and sprite.sprite_frames.get_frame_count("walk") == 6, "scene: walk has 6 frames")
	_check(sprite.sprite_frames.has_animation("attack") and sprite.sprite_frames.has_animation("skill") and sprite.sprite_frames.has_animation("hurt") and sprite.sprite_frames.has_animation("death"), "scene: all authored animations loaded")
	_check(scene.sprite_frame_size() == Vector2(48, 48), "scene: sprite frame 48x48 (%s)" % str(scene.sprite_frame_size()))
	_check(sprite.offset == Vector2(0, -22), "scene: anchor (24,46) -> offset (0,-22) (%s)" % str(sprite.offset))
	_check(sprite.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST, "scene: sprite nearest filter")
	_check(sprite.animation == "idle", "scene: starts idle animation")
	var idle_texture: Texture2D = sprite.sprite_frames.get_frame_texture("idle", 0)
	_check(idle_texture != null and idle_texture.get_size() == Vector2(48, 48), "scene: idle frame texture 48x48")
	await _free_spawn(spawned)

func _test_player_movement_and_animation() -> void:
	var context := _load_context()
	var spawned := await _spawn_scene(context)
	var scene: Node2D = spawned["scene"]
	var model: Dictionary = context["model"]
	var service = ExplorationService.new()
	service.configure(model)
	var adapter = InputAdapter.new()
	adapter.set_world_active(true)
	var controller = PlayerController.new()
	controller.setup(service, scene.player_body(), adapter, scene)
	_check(scene.sprite_animation_name() == "idle", "move: idle before input")
	var body: CharacterBody2D = scene.player_body()
	# Движение вправо 10 кадров → 16 px, анимация walk.
	adapter.set_touch_axis(Vector2.RIGHT)
	var moved_result: Dictionary = {}
	for i in range(10):
		moved_result = controller.update(DT)
	_check(bool(moved_result.get("moved", false)), "move: domain reports movement")
	_check(absf(service.position().x - 384.0) < 0.01, "move: domain moved 16 px right (got %s)" % str(service.position()))
	_check(body.position == service.position(), "move: CharacterBody2D synced with domain position")
	_check(scene.sprite_animation_name() == "walk", "move: animation switched to walk while moving (got %s)" % scene.sprite_animation_name())
	_check(service.facing() == "right", "move: facing right")
	_check(scene.sprite_frame_size() == Vector2(48, 48), "move: walk frames are 48x48 authored")
	var camera: Camera2D = scene.camera_node()
	_check(absf(camera.position.x - 384.0) < 0.01 and camera.position.y == 268.0, "move: camera follows within limits (got %s)" % str(camera.position))
	# Остановка → idle.
	adapter.set_touch_axis(Vector2.ZERO)
	var stopped_result: Dictionary = controller.update(DT)
	_check(not bool(stopped_result.get("moved", true)), "move: stops without input")
	_check(scene.sprite_animation_name() == "idle", "move: animation switched back to idle")
	_check(body.position == service.position(), "move: body stays synced when idle")
	# Клавиатурный ввод через InputAdapter: удержание D → ось вправо, отпускание → 0.
	adapter.reset_world_state()
	var key_down := InputEventKey.new()
	key_down.physical_keycode = KEY_D
	key_down.pressed = true
	_check(adapter.handle_world_key_event(key_down), "move: keyboard D consumed")
	_check(adapter.world_axis() == Vector2.RIGHT, "move: keyboard axis right")
	for i in range(5):
		controller.update(DT)
	_check(body.position.x > 384.0, "move: keyboard moves player")
	_check(scene.sprite_animation_name() == "walk", "move: keyboard walk animation")
	var key_up := InputEventKey.new()
	key_up.physical_keycode = KEY_D
	key_up.pressed = false
	_check(adapter.handle_world_key_event(key_up), "move: keyboard release consumed")
	_check(adapter.world_axis() == Vector2.ZERO, "move: axis zero after release")
	controller.update(DT)
	_check(scene.sprite_animation_name() == "idle", "move: idle after key release")
	await _free_spawn(spawned)

func _test_collision_sync() -> void:
	var context := _load_context()
	var spawned := await _spawn_scene(context)
	var scene: Node2D = spawned["scene"]
	var model: Dictionary = context["model"]
	var service = ExplorationService.new()
	service.configure(model)
	var adapter = InputAdapter.new()
	adapter.set_world_active(true)
	var controller = PlayerController.new()
	controller.setup(service, scene.player_body(), adapter, scene)
	_check(service.restore_position("room_camp_center", Vector2(360, 220), "right"), "collision: teleport near campfire")
	scene.apply_room(service.current_room_model(), service.position())
	adapter.set_touch_axis(Vector2(1.0, 1.0))
	for i in range(10):
		controller.update(DT)
	_check(absf(scene.player_body().position.x - 362.0) < 0.001, "collision: body stopped at campfire edge 362 (got %.3f)" % scene.player_body().position.x)
	_check(scene.player_body().position.y > 230.0, "collision: body slid down with domain")
	_check(scene.player_body().position == service.position(), "collision: body strictly synced")
	_check(scene.sprite_animation_name() == "walk", "collision: walking while sliding")
	adapter.set_touch_axis(Vector2.ZERO)
	controller.update(DT)
	await _free_spawn(spawned)

func _test_room_transition() -> void:
	var context := _load_context()
	var spawned := await _spawn_scene(context)
	var scene: Node2D = spawned["scene"]
	var model: Dictionary = context["model"]
	var service = ExplorationService.new()
	service.configure(model)
	var adapter = InputAdapter.new()
	adapter.set_world_active(true)
	var controller = PlayerController.new()
	controller.setup(service, scene.player_body(), adapter, scene)
	var rooms: Array = []
	controller.room_changed.connect(func(room: Dictionary, _spawn_id: String) -> void:
		rooms.append(String(room.get("id", "")))
		scene.apply_room(room, service.position())
	)
	_check(service.restore_position("room_camp_center", Vector2(344, 60), "up"), "transition: teleport near exit_north")
	scene.apply_room(service.current_room_model(), service.position())
	adapter.set_touch_axis(Vector2.UP)
	var transitioned := false
	for i in range(40):
		var result: Dictionary = controller.update(DT)
		var transition: Variant = result.get("transition", {})
		if typeof(transition) == TYPE_DICTIONARY and not (transition as Dictionary).is_empty() and bool((transition as Dictionary).get("ok", false)):
			transitioned = true
			break
	_check(transitioned, "transition: controller reports transition")
	_check(rooms == ["room_gate_path"], "transition: room_changed emitted once with gate room (%s)" % str(rooms))
	_check(scene.current_room_id() == "room_gate_path", "transition: world scene rebuilt for gate_path")
	_check(scene.current_room_ref() == "floors/camp_foothold/rooms/room_gate_path", "transition: scene room ref")
	_check(scene.player_body().position == Vector2(372, 164), "transition: body at spawn_from_camp (372,164), got %s" % str(scene.player_body().position))
	_check(scene.sprite_animation_name() == "idle", "transition: idle after room change")
	_check(scene.interactable_ids() == ["npc_gatekeeper", "object_gate"], "transition: gate_path interactables (%s)" % str(scene.interactable_ids()))
	_check(scene.interactable_area_count() == 2, "transition: two interactable zones in gate_path")
	_check(scene.ground_layer().get_used_cells().size() == 44 * 26, "transition: ground rebuilt for 44x26 gate room")
	_check(scene.zone_area_count() == 1 and String(scene.zones_root().get_child(0).get_meta("exit_id", "")) == "exit_south", "transition: exit_south zone in gate_path")
	var camera: Camera2D = scene.camera_node()
	_check(camera.limit_right == 704 and camera.limit_bottom == 416, "transition: camera limits updated to 704x416")
	_check(camera.position == Vector2(372, 180), "transition: camera clamped on new spawn/limits (got %s)" % str(camera.position))
	_check(scene.walls_body().get_child_count() == 12, "transition: gate_path has 12 wall colliders (%d)" % scene.walls_body().get_child_count())
	# Игрок снова может двигаться в новой комнате (up заблокирован Вратами, вниз — свободно).
	adapter.set_touch_axis(Vector2.DOWN)
	for i in range(10):
		controller.update(DT)
	_check(scene.player_body().position.y > 164.0, "transition: movement works in new room")
	_check(scene.sprite_animation_name() == "walk", "transition: walk animation in new room")
	adapter.set_touch_axis(Vector2.ZERO)
	controller.update(DT)
	await _free_spawn(spawned)

func _code_lines(source: String) -> String:
	var kept: Array[String] = []
	for line in source.split("\n"):
		if line.strip_edges().begins_with("#"):
			continue
		kept.append(line)
	return "\n".join(kept)

func _test_legacy_fallback_and_reconfigure() -> void:
	# Legacy/не-authored герой (старый сейв, hero_view без available): видимый
	# процедурный fallback-спрайт 24×32 (idle/walk), а не невидимый игрок.
	var context := _load_context()
	var legacy_context := {
		"model": context["model"],
		"assets": context["assets"],
		"hero_view": {},
	}
	var viewport := SubViewport.new()
	viewport.size = Vector2i(640, 360)
	root.add_child(viewport)
	await process_frame
	var packed: PackedScene = load(SCENE_PATH)
	var scene: Node2D = packed.instantiate()
	scene.configure({
		"model": legacy_context["model"],
		"assets": legacy_context["assets"],
		"hero_view": {},
		"hero_id": "h001",
		"hero_name": "Путник",
	})
	viewport.add_child(scene)
	await process_frame
	await process_frame
	_check(not scene.has_authored_sprite(), "legacy fallback: not authored sprite")
	_check(scene.has_player_visual(), "legacy fallback: visible player sprite exists")
	_check(scene.uses_fallback_sprite(), "legacy fallback: fallback flag set")
	var sprite: AnimatedSprite2D = scene.animated_sprite()
	_check(sprite.sprite_frames != null and sprite.sprite_frames.has_animation("idle") and sprite.sprite_frames.get_frame_count("idle") == 2, "legacy fallback: idle has 2 frames")
	_check(sprite.sprite_frames.has_animation("walk") and sprite.sprite_frames.get_frame_count("walk") == 2, "legacy fallback: walk has 2 frames")
	_check(scene.sprite_frame_size() == Vector2(24, 32), "legacy fallback: frame 24x32 (%s)" % str(scene.sprite_frame_size()))
	_check(sprite.offset == Vector2(0, -16), "legacy fallback: anchor bottom-center offset (0,-16) (%s)" % str(sprite.offset))
	_check(sprite.animation == "idle", "legacy fallback: starts idle")
	# Движение переключает idle→walk и синхронизирует тело.
	var model: Dictionary = context["model"]
	var service = ExplorationService.new()
	service.configure(model)
	var adapter = InputAdapter.new()
	adapter.set_world_active(true)
	var controller = PlayerController.new()
	controller.setup(service, scene.player_body(), adapter, scene)
	adapter.set_touch_axis(Vector2.RIGHT)
	for i in range(5):
		controller.update(DT)
	_check(scene.sprite_animation_name() == "walk", "legacy fallback: walk animation while moving")
	_check(scene.player_body().position == service.position(), "legacy fallback: body synced")
	adapter.set_touch_axis(Vector2.ZERO)
	controller.update(DT)
	_check(scene.sprite_animation_name() == "idle", "legacy fallback: idle after release")
	# Повторная конфигурация того же экземпляра (authored-герой + то же окружение):
	# ресурсы пересобираются, тайлы и кадры заменяются (L-7).
	scene.configure({
		"model": context["model"],
		"assets": context["assets"],
		"hero_view": context["hero_view"],
		"hero_id": "magnus",
		"hero_name": "Магнус",
	})
	await process_frame
	_check(scene.has_authored_sprite(), "reconfigure: authored sprite restored")
	_check(not scene.uses_fallback_sprite(), "reconfigure: fallback flag cleared")
	_check(scene.sprite_frame_size() == Vector2(48, 48), "reconfigure: authored frame 48x48")
	_check(scene.animated_sprite().offset == Vector2(0, -22), "reconfigure: authored anchor offset (0,-22)")
	_check(scene.ground_layer().get_used_cells().size() == 46 * 28, "reconfigure: tiles rebuilt after configure")
	if scene.get_parent() != null:
		scene.get_parent().remove_child(scene)
	scene.free()
	viewport.queue_free()
	await process_frame

func _test_boundaries() -> void:
	var source := FileAccess.get_file_as_string("res://scripts/presentation/world/world_scene.gd")
	_check(not source.is_empty(), "boundary: world_scene.gd readable")
	var code := _code_lines(source)
	for forbidden in ["FileAccess", "DirAccess", "ContentRegistry", "GameSession", "SaveManager", "FloorContentLoader", "JSON.parse"]:
		_check(not code.contains(forbidden), "boundary: world_scene.gd free of %s" % forbidden)
	var controller_source := FileAccess.get_file_as_string("res://scripts/presentation/world/player_controller.gd")
	var controller_code := _code_lines(controller_source)
	for forbidden2 in ["FileAccess", "DirAccess", "ContentRegistry", "GameSession", "ExplorationService.new", "static_body", "move_and_slide"]:
		_check(not controller_code.contains(forbidden2), "boundary: player_controller.gd free of %s" % forbidden2)
