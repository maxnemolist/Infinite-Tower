extends Node2D
## WorldScene — контроллер сцены мира (этап 2A; docs/WORLD_EXPLORATION.md).
## Строит комнату по нормализованной модели FloorContentLoader: тайлы
## (TileMapLayer + TileSet из PNG окружения), пропсы и интерактивные объекты
## (Sprite2D + Area2D-зоны), статические коллайдеры (StaticBody2D), зоны
## переходов/триггеров (Area2D), границы камеры (Camera2D limits), Y-sort.
## Ведомый герой — CharacterBody2D + AnimatedSprite2D по authored-манифесту
## Магнуса (48×48, anchor (24,46), nearest). Позиция игрока — из домена
## ExplorationService (сцена только синхронизирует узел).
##
## Сцена не читает файлы и не знает о GameSession: получает модель, AssetLibrary
## и view-модель героя через configure().

const TILE_SIZE := 16
const TILE_SOURCE_ID := 0
const INTERACT_AREA_RADIUS := 20.0
const WORLD_VIEW_HALF := Vector2(320.0, 180.0)

var model: Dictionary = {}
var assets = null
var hero_view: Dictionary = {}
var hero_id := ""
var hero_name := ""

const FALLBACK_FRAME_SIZE := Vector2i(24, 32)
const FALLBACK_ANCHOR := Vector2(12.0, 32.0)

var _room: Dictionary = {}
var _tileset: TileSet = null
var _built := false
var _facing := "down"
var _fallback_visual := false

func _ready() -> void:
	_ensure_built()
	if _room.is_empty() and not model.is_empty():
		var entry_room_id := String((model.get("entry", {}) as Dictionary).get("room_id", ""))
		var entry_spawn_id := String((model.get("entry", {}) as Dictionary).get("spawn_id", ""))
		var rooms: Dictionary = model.get("rooms", {})
		if typeof(rooms) == TYPE_DICTIONARY and rooms.has(entry_room_id):
			var room_model: Dictionary = rooms[entry_room_id]
			var spawn_position := Vector2.ZERO
			var spawns: Dictionary = room_model.get("spawns", {})
			if spawns.has(entry_spawn_id):
				spawn_position = spawns[entry_spawn_id] as Vector2
			elif not spawns.is_empty():
				var keys: Array = spawns.keys()
				keys.sort()
				spawn_position = spawns[String(keys[0])] as Vector2
			apply_room(room_model, spawn_position)

## Передаёт модели до/после добавления в дерево.
func configure(context: Dictionary) -> void:
	model = {}
	var raw_model: Variant = context.get("model", {})
	if typeof(raw_model) == TYPE_DICTIONARY:
		model = raw_model
	assets = context.get("assets", null)
	hero_view = {}
	var raw_view: Variant = context.get("hero_view", {})
	if typeof(raw_view) == TYPE_DICTIONARY:
		hero_view = raw_view
	hero_id = String(context.get("hero_id", ""))
	hero_name = String(context.get("hero_name", ""))
	# Повторная конфигурация (другое окружение/герой) пересобирает ресурсы с нуля.
	_tileset = null
	_built = false
	_room = {}
	_fallback_visual = false
	var existing_sprite := animated_sprite()
	if existing_sprite != null:
		existing_sprite.sprite_frames = null
	var existing_layers: Array = [ground_layer(), decor_layer()]
	for layer in existing_layers:
		if layer != null:
			layer.clear()
			layer.tile_set = null
	if is_inside_tree():
		_ready()

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_ensure_tileset()
	_ensure_player_frames()

func _ensure_tileset() -> void:
	var env: Dictionary = model.get("environment", {})
	if _tileset != null or env.is_empty():
		return
	var texture: Texture2D = null
	if assets != null and assets.has_method("texture_from_path"):
		texture = assets.texture_from_path(String(env.get("sheet_path", "")))
	var tile_set := TileSet.new()
	tile_set.tile_size = Vector2i(TILE_SIZE, TILE_SIZE)
	if texture != null:
		var atlas := TileSetAtlasSource.new()
		atlas.texture = texture
		atlas.texture_region_size = Vector2i(TILE_SIZE, TILE_SIZE)
		var tiles: Dictionary = env.get("tiles", {})
		for raw_tile_id in tiles.keys():
			var coords: Vector2i = tiles[raw_tile_id]
			if coords.x >= 0 and coords.y >= 0 and not atlas.has_tile(coords):
				atlas.create_tile(coords)
		tile_set.add_source(atlas, TILE_SOURCE_ID)
	_tileset = tile_set
	for layer in [ground_layer(), decor_layer()]:
		if layer != null:
			layer.tile_set = _tileset
			layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func _ensure_player_frames() -> void:
	var sprite := animated_sprite()
	if sprite == null or sprite.sprite_frames != null:
		return
	sprite.centered = true
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if _build_authored_frames(sprite):
		_fallback_visual = false
		if sprite.sprite_frames.has_animation("idle"):
			sprite.play("idle")
		return
	# Legacy/не-authored герой (старые сейвы, fallback): видимый процедурный
	# мини-спрайт 24×32 (idle/walk), чтобы ведомый герой не был невидимым.
	_build_fallback_frames(sprite)
	_fallback_visual = true
	sprite.offset = Vector2(FALLBACK_FRAME_SIZE.x * 0.5 - FALLBACK_ANCHOR.x, FALLBACK_FRAME_SIZE.y * 0.5 - FALLBACK_ANCHOR.y)
	sprite.play("idle")

func _build_authored_frames(sprite: AnimatedSprite2D) -> bool:
	if not bool(hero_view.get("available", false)) or assets == null:
		return false
	var animations: Dictionary = hero_view.get("animations", {})
	if animations.is_empty():
		return false
	var frame_w := 48
	var frame_h := 48
	var anchor := Vector2(24.0, 46.0)
	var raw_frame_size: Variant = hero_view.get("frame_size", {})
	if typeof(raw_frame_size) == TYPE_DICTIONARY:
		frame_w = int((raw_frame_size as Dictionary).get("width", frame_w))
		frame_h = int((raw_frame_size as Dictionary).get("height", frame_h))
	var raw_anchor: Variant = hero_view.get("anchor", {})
	if typeof(raw_anchor) == TYPE_DICTIONARY:
		anchor = Vector2(float((raw_anchor as Dictionary).get("x", 24)), float((raw_anchor as Dictionary).get("y", 46)))
	var frames := SpriteFrames.new()
	if frames.has_animation("default"):
		frames.remove_animation("default")
	for raw_name in animations.keys():
		var anim_name := String(raw_name)
		var anim: Dictionary = animations[raw_name]
		frames.add_animation(anim_name)
		frames.set_animation_speed(anim_name, maxf(1.0, float(anim.get("fps", 8))))
		frames.set_animation_loop(anim_name, bool(anim.get("loop", false)))
		for raw_path in (anim.get("frames", []) as Array):
			var texture: Texture2D = assets.texture_from_path(String(raw_path))
			if texture != null:
				frames.add_frame(anim_name, texture)
	if not frames.has_animation("idle") or frames.get_frame_count("idle") == 0:
		return false
	sprite.sprite_frames = frames
	sprite.offset = Vector2(float(frame_w) * 0.5 - anchor.x, float(frame_h) * 0.5 - anchor.y)
	return true

func _build_fallback_frames(sprite: AnimatedSprite2D) -> void:
	var frames := SpriteFrames.new()
	if frames.has_animation("default"):
		frames.remove_animation("default")
	frames.add_animation("idle")
	frames.set_animation_speed("idle", 4.0)
	frames.set_animation_loop("idle", true)
	frames.add_animation("walk")
	frames.set_animation_speed("walk", 8.0)
	frames.set_animation_loop("walk", true)
	var tint := _fallback_tint()
	frames.add_frame("idle", _fallback_frame(false, tint, 0))
	frames.add_frame("idle", _fallback_frame(false, tint, 1))
	frames.add_frame("walk", _fallback_frame(true, tint, 0))
	frames.add_frame("walk", _fallback_frame(true, tint, 1))
	sprite.sprite_frames = frames

func _fallback_tint() -> Color:
	var palette := [Color("3a5a8a"), Color("7a4a8a"), Color("3a7a5a"), Color("8a5a3a"), Color("5a6a7a")]
	if hero_id.is_empty():
		return palette[0]
	var hash_value := 0
	for index in range(hero_id.length()):
		hash_value = (hash_value * 31 + hero_id.unicode_at(index)) & 0x7fffffff
	return palette[hash_value % palette.size()]

func _fallback_frame(walking: bool, tint: Color, phase: int) -> ImageTexture:
	var image := Image.create(FALLBACK_FRAME_SIZE.x, FALLBACK_FRAME_SIZE.y, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	var outline := Color("17211c")
	var skin := Color("d8a878")
	var leather := Color("5a3c26")
	var _bob := 1 if (not walking and phase == 1) else 0
	# Ноги (в шаге — попеременно).
	var left_lift := 1 if (walking and phase == 0) else 0
	var right_lift := 1 if (walking and phase == 1) else 0
	for y in range(26, 32):
		for x in range(7, 11):
			if y < 29 + left_lift:
				image.set_pixel(x, y, leather)
			elif y == 31 or x == 7:
				image.set_pixel(x, y, outline)
	for y in range(26, 32):
		for x in range(13, 17):
			if y < 29 + right_lift:
				image.set_pixel(x, y, leather)
			elif y == 31 or x == 16:
				image.set_pixel(x, y, outline)
	# Плащ/тело.
	for y in range(12, 27):
		var inset := 1 if y < 20 else 0
		for x in range(5 + inset, 19 - inset):
			var color := tint if (x + y) % 5 != 0 else tint.darkened(0.25)
			if x == 3 + inset or x == 18 - inset or y == 12 or y == 26:
				color = outline
			image.set_pixel(x, y, color)
	# Пояс.
	for x in range(6, 18):
		image.set_pixel(x, 21, Color("a9782a"))
	# Голова.
	for y in range(4, 12):
		for x in range(8, 16):
			var color := skin
			if x == 8 or x == 15 or y == 4 or y == 11:
				color = outline
			elif y <= 6:
				color = tint.darkened(0.3)
			image.set_pixel(x, y, color)
	image.set_pixel(10, 8, outline)
	image.set_pixel(13, 8, outline)
	return ImageTexture.create_from_image(image)

## Применяет комнату: тайлы, пропсы, интерактивные объекты, коллайдеры, зоны, камера.
func apply_room(room_model: Dictionary, player_position: Variant = null) -> void:
	_room = room_model
	if not is_inside_tree():
		return
	_ensure_built()
	_build_tiles(room_model)
	_build_props(room_model)
	_build_interactables(room_model)
	_build_walls(room_model)
	_build_zones(room_model)
	_apply_camera_limits(room_model)
	if player_position != null and typeof(player_position) == TYPE_VECTOR2:
		var body := player_body()
		if body != null:
			body.position = player_position as Vector2
		_sync_camera(player_position as Vector2)
		_apply_animation(false)
	elif player_body() != null:
		_sync_camera(player_body().position)
		_apply_animation(false)

func room_model() -> Dictionary:
	return _room

func current_room_id() -> String:
	return String(_room.get("id", ""))

func current_room_ref() -> String:
	return String(_room.get("ref", ""))

func set_player_state(new_position: Vector2, moving: bool, facing: String = "") -> void:
	if not is_inside_tree():
		return
	var body := player_body()
	if body != null:
		body.position = new_position
	if not facing.is_empty():
		_facing = facing
		var sprite := animated_sprite()
		if sprite != null:
			sprite.flip_h = _facing == "left"
	_sync_camera(new_position)
	_apply_animation(moving)

func _apply_animation(moving: bool) -> void:
	var sprite := animated_sprite()
	if sprite == null or sprite.sprite_frames == null:
		return
	var target := "walk" if moving else "idle"
	if not sprite.sprite_frames.has_animation(target):
		target = "idle"
	if not sprite.sprite_frames.has_animation(target):
		return
	if sprite.animation != target:
		sprite.play(target)

func _sync_camera(player_position: Vector2) -> void:
	var camera := camera_node()
	if camera == null:
		return
	camera.position = clamped_camera_position(player_position)

## Позиция камеры с учётом границ комнаты и фиксированного вьюпорта мира 640×360.
func clamped_camera_position(player_position: Vector2) -> Vector2:
	var bounds: Rect2 = _room.get("bounds_px", Rect2(0.0, 0.0, 640.0, 360.0))
	var half := WORLD_VIEW_HALF
	var camera_x := 0.0
	if bounds.size.x <= half.x * 2.0:
		camera_x = bounds.position.x + bounds.size.x * 0.5
	else:
		camera_x = clampf(player_position.x, bounds.position.x + half.x, bounds.end.x - half.x)
	var camera_y := 0.0
	if bounds.size.y <= half.y * 2.0:
		camera_y = bounds.position.y + bounds.size.y * 0.5
	else:
		camera_y = clampf(player_position.y, bounds.position.y + half.y, bounds.end.y - half.y)
	return Vector2(camera_x, camera_y)

## Есть ли у ведущего героя authored-кадры (не процедурный плейсхолдер).
func has_authored_sprite() -> bool:
	var sprite := animated_sprite()
	if sprite == null or sprite.sprite_frames == null:
		return false
	return not _fallback_visual and sprite.sprite_frames.has_animation("idle") and sprite.sprite_frames.get_frame_count("idle") > 0

## Есть ли видимый спрайт игрока (authored или fallback для legacy-героя).
func has_player_visual() -> bool:
	var sprite := animated_sprite()
	if sprite == null or sprite.sprite_frames == null:
		return false
	return sprite.sprite_frames.has_animation("idle") and sprite.sprite_frames.get_frame_count("idle") > 0

## Используется ли процедурный fallback-спрайт (legacy/не-authored герой).
func uses_fallback_sprite() -> bool:
	return _fallback_visual

func sprite_animation_name() -> String:
	var sprite := animated_sprite()
	return sprite.animation if sprite != null else ""

func sprite_frame_size() -> Vector2:
	var sprite := animated_sprite()
	if sprite == null or sprite.sprite_frames == null or not sprite.sprite_frames.has_animation("idle"):
		return Vector2.ZERO
	var texture: Texture2D = sprite.sprite_frames.get_frame_texture("idle", 0)
	return texture.get_size() if texture != null else Vector2.ZERO

# --- Сборка комнаты -------------------------------------------------------------

func _build_tiles(room_model: Dictionary) -> void:
	var env: Dictionary = model.get("environment", {})
	var tiles: Dictionary = env.get("tiles", {})
	var ground := ground_layer()
	var decor := decor_layer()
	if ground == null or decor == null:
		return
	ground.clear()
	decor.clear()
	if _tileset == null or _tileset.get_source_count() == 0:
		return
	var size: Dictionary = room_model.get("size", {})
	var width := int(size.get("w", 0))
	var height := int(size.get("h", 0))
	var layers: Dictionary = room_model.get("layers", {})
	var ground_layer_data: Dictionary = layers.get("ground", {})
	var fill_id := String(ground_layer_data.get("fill", ""))
	var patches: Array = ground_layer_data.get("patches", [])
	for y in range(height):
		for x in range(width):
			var tile_id := fill_id
			for raw_patch in patches:
				var patch: Dictionary = raw_patch
				var rect: Rect2i = patch.get("rect_tiles", Rect2i())
				if rect.has_point(Vector2i(x, y)):
					tile_id = String(patch.get("tile", tile_id))
			_set_cell(ground, x, y, tiles, tile_id)
	var decor_data: Dictionary = layers.get("decor", {})
	for raw_tile in (decor_data.get("tiles", []) as Array):
		var decor_entry: Dictionary = raw_tile
		var tile_name := String(decor_entry.get("tile", ""))
		var rect: Rect2i = decor_entry.get("rect_tiles", Rect2i())
		for y in range(rect.position.y, rect.end.y):
			for x in range(rect.position.x, rect.end.x):
				_set_cell(decor, x, y, tiles, tile_name)

func _set_cell(layer: TileMapLayer, x: int, y: int, tiles: Dictionary, tile_id: String) -> void:
	if not tiles.has(tile_id):
		return
	var coords: Vector2i = tiles[tile_id]
	layer.set_cell(Vector2i(x, y), TILE_SOURCE_ID, coords)

func _build_props(room_model: Dictionary) -> void:
	var root := props_root()
	if root == null:
		return
	_clear_children(root)
	var index := 0
	for raw_prop in (room_model.get("props", []) as Array):
		var prop: Dictionary = raw_prop
		var sprite := _make_anchor_sprite(_sprite_texture(String(prop.get("sprite_key", ""))))
		sprite.name = "prop_%d" % index
		sprite.position = prop.get("position", Vector2.ZERO) as Vector2
		root.add_child(sprite)
		index += 1

func _build_interactables(room_model: Dictionary) -> void:
	var root := interactables_root()
	if root == null:
		return
	_clear_children(root)
	for group_key in ["npcs", "objects"]:
		for raw_item in (room_model.get(group_key, []) as Array):
			var item: Dictionary = raw_item
			var item_id := String(item.get("id", ""))
			var holder := Node2D.new()
			holder.name = "interactable_%s" % item_id
			holder.position = item.get("position", Vector2.ZERO) as Vector2
			holder.set_meta("interactable_id", item_id)
			holder.set_meta("target_ref", String(item.get("ref", "")))
			holder.set_meta("persistence_id", String(item.get("persistence_id", "")))
			holder.set_meta("kind", String(item.get("kind", "object")))
			holder.y_sort_enabled = true
			var sprite := _make_anchor_sprite(_sprite_texture(String(item.get("sprite_key", ""))))
			sprite.name = "Sprite"
			holder.add_child(sprite)
			var area := Area2D.new()
			area.name = "Area2D"
			area.collision_layer = 0
			area.collision_mask = 0
			area.monitoring = false
			area.monitorable = false
			area.position = Vector2(0.0, -8.0)
			var shape := CollisionShape2D.new()
			var circle := CircleShape2D.new()
			circle.radius = INTERACT_AREA_RADIUS
			shape.shape = circle
			area.add_child(shape)
			area.set_meta("interactable_id", item_id)
			area.set_meta("target_ref", String(item.get("ref", "")))
			holder.add_child(area)
			root.add_child(holder)

func _build_walls(room_model: Dictionary) -> void:
	var walls := walls_body()
	if walls == null:
		return
	_clear_children(walls)
	for raw_solid in (room_model.get("solids", []) as Array):
		var solid: Rect2 = raw_solid
		var shape := RectangleShape2D.new()
		shape.size = solid.size
		var collider := CollisionShape2D.new()
		collider.shape = shape
		collider.position = solid.get_center()
		walls.add_child(collider)

func _build_zones(room_model: Dictionary) -> void:
	var root := zones_root()
	if root == null:
		return
	_clear_children(root)
	for raw_exit in (room_model.get("exits", []) as Array):
		var exit: Dictionary = raw_exit
		var rect: Rect2 = exit.get("rect", Rect2())
		var zone := _make_rect_area(Vector2i(int(rect.size.x), int(rect.size.y)), rect.get_center())
		zone.name = "zone_%s" % String(exit.get("id", ""))
		zone.set_meta("exit_id", String(exit.get("id", "")))
		zone.set_meta("to_room_ref", String(exit.get("to_room_ref", "")))
		zone.set_meta("to_spawn_id", String(exit.get("to_spawn_id", "")))
		root.add_child(zone)
	for raw_trigger in (room_model.get("triggers", []) as Array):
		var trigger: Dictionary = raw_trigger
		var trigger_rect: Rect2 = trigger.get("rect", Rect2())
		var trigger_zone := _make_rect_area(Vector2i(int(trigger_rect.size.x), int(trigger_rect.size.y)), trigger_rect.get_center())
		trigger_zone.name = "trigger_%s" % String(trigger.get("id", ""))
		trigger_zone.set_meta("trigger_id", String(trigger.get("id", "")))
		trigger_zone.set_meta("trigger_kind", String(trigger.get("kind", "")))
		root.add_child(trigger_zone)

func _make_rect_area(shape_size: Vector2i, center: Vector2) -> Area2D:
	var area := Area2D.new()
	area.collision_layer = 0
	area.collision_mask = 0
	area.monitoring = false
	area.monitorable = false
	area.position = center
	var collider := CollisionShape2D.new()
	var rect_shape := RectangleShape2D.new()
	rect_shape.size = Vector2(maxf(1.0, float(shape_size.x)), maxf(1.0, float(shape_size.y)))
	collider.shape = rect_shape
	area.add_child(collider)
	return area

func _apply_camera_limits(room_model: Dictionary) -> void:
	var camera := camera_node()
	if camera == null:
		return
	var bounds: Rect2 = room_model.get("bounds_px", Rect2())
	camera.limit_left = int(bounds.position.x)
	camera.limit_top = int(bounds.position.y)
	camera.limit_right = int(bounds.end.x)
	camera.limit_bottom = int(bounds.end.y)
	camera.position_smoothing_enabled = false
	camera.zoom = Vector2.ONE
	if is_inside_tree():
		camera.make_current()

func _make_anchor_sprite(texture: Texture2D) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = texture
	sprite.centered = true
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if texture != null:
		sprite.offset = Vector2(0.0, -texture.get_height() * 0.5)
	return sprite

func _sprite_texture(sprite_key: String) -> Texture2D:
	if sprite_key.is_empty() or assets == null or not assets.has_method("texture_from_path"):
		return null
	var env: Dictionary = model.get("environment", {})
	var sprites: Dictionary = env.get("sprites", {})
	if not sprites.has(sprite_key):
		return null
	return assets.texture_from_path(String(sprites[sprite_key]))

func _clear_children(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.free()

# --- Доступ к узлам сцены ---------------------------------------------------------

func ground_layer() -> TileMapLayer:
	return get_node_or_null("GroundLayer") as TileMapLayer

func decor_layer() -> TileMapLayer:
	return get_node_or_null("DecorLayer") as TileMapLayer

func entities_root() -> Node2D:
	return get_node_or_null("Entities") as Node2D

func props_root() -> Node2D:
	return get_node_or_null("Entities/Props") as Node2D

func interactables_root() -> Node2D:
	return get_node_or_null("Entities/Interactables") as Node2D

func player_body() -> CharacterBody2D:
	return get_node_or_null("Entities/Player") as CharacterBody2D

func animated_sprite() -> AnimatedSprite2D:
	return get_node_or_null("Entities/Player/AnimatedSprite2D") as AnimatedSprite2D

func player_collision_shape() -> CollisionShape2D:
	return get_node_or_null("Entities/Player/CollisionShape2D") as CollisionShape2D

func walls_body() -> StaticBody2D:
	return get_node_or_null("Walls") as StaticBody2D

func zones_root() -> Node2D:
	return get_node_or_null("Zones") as Node2D

func camera_node() -> Camera2D:
	return get_node_or_null("Camera2D") as Camera2D

## Количество Area2D-зон взаимодействия (объекты + NPC) в текущей комнате.
func interactable_area_count() -> int:
	var root := interactables_root()
	if root == null:
		return 0
	var count := 0
	for child in root.get_children():
		for grandchild in child.get_children():
			if grandchild is Area2D:
				count += 1
	return count

## Количество Area2D зон переходов/триггеров.
func zone_area_count() -> int:
	var root := zones_root()
	if root == null:
		return 0
	var count := 0
	for child in root.get_children():
		if child is Area2D:
			count += 1
	return count

func interactable_ids() -> Array:
	var ids: Array = []
	var root := interactables_root()
	if root == null:
		return ids
	for child in root.get_children():
		ids.append(String(child.get_meta("interactable_id", "")))
	ids.sort()
	return ids
