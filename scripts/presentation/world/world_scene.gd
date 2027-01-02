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

const ActorBubbleLayer = preload("res://scripts/presentation/world/actor_bubble_layer.gd")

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

# --- Этап 7a: живые актёры хаба (герои/обыватели по расписанию) --------------------
# Актёр — лёгкий AnimatedSprite2D-узел (24×32, nearest) в координатах мира; позиция
# и анимация детерминированы (id/фаза) и не зависят от домена/сессии.
const ACTOR_TALK_RANGE := 36.0
const ACTOR_PATROL_HALF_SPAN := 8.0
const ACTOR_PATROL_SPEED := 10.0
const ACTOR_BUBBLE_TTL := 4.5
const ACTOR_BUBBLE_FADE := 0.7
const ACTOR_AUTO_BUBBLE_INTERVAL := 5.5
const ACTOR_MAX_BUBBLES := 3
const ACTOR_BUBBLE_MAX_TEXT := 120
# Слоты вокруг точки хаба (смещения от позиции объекта; детерминированный перебор).
const ACTOR_HUB_OFFSETS := [
	Vector2(-30.0, 22.0), Vector2(30.0, 22.0), Vector2(-48.0, 28.0), Vector2(48.0, 28.0),
	Vector2(0.0, 30.0), Vector2(-20.0, 38.0), Vector2(20.0, 38.0)
]
const ACTOR_MOOD_THRESHOLDS := [0, 25, 45, 70, 90]
const ACTOR_MOOD_LABELS := ["подавленное", "тревожное", "ровное", "бодрое", "восторженное"]
# Палитры профессий обывателей (оригинальные, в духе палитр ProceduralArt:
# повар/плотник/торговец/сказитель/кузнец/травник + fallback).
const CITIZEN_ACTOR_PALETTES := {
	"cook": {"primary": Color("e8dcc0"), "accent": Color("b8483a"), "dark": Color("5a3c26")},
	"carpenter": {"primary": Color("b07a46"), "accent": Color("c39a66"), "dark": Color("5a3c26")},
	"merchant": {"primary": Color("c39a66"), "accent": Color("f0bf4a"), "dark": Color("5a3c26")},
	"storyteller": {"primary": Color("3a5a8a"), "accent": Color("f0bf4a"), "dark": Color("263c61")},
	"blacksmith": {"primary": Color("4c525e"), "accent": Color("f7a02c"), "dark": Color("17211c")},
	"herbalist": {"primary": Color("4f8a4a"), "accent": Color("63a455"), "dark": Color("1c3f26")}
}
const CITIZEN_ACTOR_FALLBACK_PALETTE := {"primary": Color("6a727e"), "accent": Color("f0bf4a"), "dark": Color("17211c")}
const HERO_ACTOR_TINTS := [Color("3a5a8a"), Color("7a4a8a"), Color("3a7a5a"), Color("8a5a3a"), Color("5a6a7a")]

var hub_actors_payload: Dictionary = {"actors": [], "phase": "", "guild_time": 0}
var _actor_entries: Array = []
var _actor_bubble_layer = null
var _actor_time := 0.0
var _auto_bubble_timer := 0.0
var _auto_bubble_index := 0
var _active_bubbles: Array = []
var _actor_signature := ""
var _actors_built := false
var _actors_auto_process := true
var _hub_marker_texture: ImageTexture = null
var _last_bubble_signature := ""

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
	# Этап 7a: актёры хаба (расписание) приходят из application-слоя готовыми данными.
	_set_hub_actor_payload(context.get("hub_actors", {}))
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
	if hero_id.is_empty():
		return HERO_ACTOR_TINTS[0]
	return _fallback_tint_for(hero_id)

func _fallback_tint_for(actor_id: String) -> Color:
	if actor_id.is_empty():
		return HERO_ACTOR_TINTS[0]
	var hash_value := 0
	for index in range(actor_id.length()):
		hash_value = (hash_value * 31 + actor_id.unicode_at(index)) & 0x7fffffff
	return HERO_ACTOR_TINTS[hash_value % HERO_ACTOR_TINTS.size()]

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
	# Этап 7a: актёры хаба для новой комнаты (по расписанию, у объектов с hub_location_id).
	_rebuild_actors()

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
			# Этап 7a: маркер точки хаба над зданием (ромб-указатель с подсказкой).
			if not String(item.get("hub_location_id", "")).strip_edges().is_empty():
				var marker := Sprite2D.new()
				marker.name = "HubMarker"
				marker.texture = _hub_marker()
				marker.centered = true
				marker.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
				var sprite_height: float = float(sprite.texture.get_height()) if sprite.texture != null else 16.0
				marker.position = Vector2(0.0, -sprite_height - 8.0)
				marker.set_meta("hub_marker", true)
				holder.add_child(marker)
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

## Маркер точки хаба (7×7: тёмный контур, золотой ромб, бирюзовая искра).
func _hub_marker() -> ImageTexture:
	if _hub_marker_texture != null:
		return _hub_marker_texture
	var image := Image.create(7, 7, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	var gold := Color("f0bf4a")
	var teal := Color("6fe3e8")
	var outline := Color("17211c")
	for y in range(7):
		for x in range(7):
			var dist := absi(x - 3) + absi(y - 3)
			if dist <= 3:
				image.set_pixel(x, y, outline if dist == 3 else gold)
	image.set_pixel(3, 3, teal)
	image.set_pixel(2, 2, Color("ffe27a"))
	_hub_marker_texture = ImageTexture.create_from_image(image)
	return _hub_marker_texture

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

# --- Этап 7a: живые актёры хаба (вид сверху, по расписанию) ------------------------

func _process(delta: float) -> void:
	if not is_inside_tree() or not _actors_auto_process:
		return
	if _actor_entries.is_empty() and _active_bubbles.is_empty():
		return
	advance_actors(delta)

## Включает/выключает автоматическое продвижение анимации актёров в `_process`
## (тесты вызывают `advance_actors(delta)` вручную для детерминизма).
func set_actor_animation_enabled(enabled: bool) -> void:
	_actors_auto_process = enabled

func _make_actor_signature(payload: Dictionary) -> String:
	var parts: Array[String] = [String(payload.get("phase", "")), str(int(payload.get("guild_time", 0)))]
	for raw in (payload.get("actors", []) as Array):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var actor: Dictionary = raw
		parts.append("%s|%s|%s|%s|%d|%s|%s|%s|%s|%s" % [
			String(actor.get("kind", "")), String(actor.get("id", "")),
			String(actor.get("location_id", "")), String(actor.get("activity", "")), int(actor.get("mood", 60)),
			String(actor.get("name", "")), String(actor.get("profession_name", "")),
			String(actor.get("class", "")), String(actor.get("rarity", "")), String(actor.get("quote", ""))
		])
	return "\n".join(parts)

func _normalize_actor_payload(raw: Variant) -> Dictionary:
	var actors: Array = []
	var phase := ""
	var guild_time := 0
	if typeof(raw) == TYPE_DICTIONARY:
		var source: Dictionary = raw
		phase = String(source.get("phase", ""))
		guild_time = int(source.get("guild_time", 0))
		var raw_actors: Variant = source.get("actors", [])
		if typeof(raw_actors) == TYPE_ARRAY:
			for raw_actor in (raw_actors as Array):
				if typeof(raw_actor) == TYPE_DICTIONARY:
					actors.append((raw_actor as Dictionary).duplicate(true))
	return {"actors": actors, "phase": phase, "guild_time": guild_time}

func _set_hub_actor_payload(raw: Variant) -> void:
	hub_actors_payload = _normalize_actor_payload(raw)
	_actor_signature = _make_actor_signature(hub_actors_payload)
	_actors_built = false

## Обновляет список актёров хаба (расписание из сессии). Возвращает true, если
## состав/фаза изменились и узлы перестроены.
func set_hub_actors(raw: Variant) -> bool:
	var payload := _normalize_actor_payload(raw)
	var signature := _make_actor_signature(payload)
	if signature == _actor_signature and _actors_built:
		return false
	hub_actors_payload = payload
	_actor_signature = signature
	_rebuild_actors()
	return true

## Точки хаба текущей комнаты: {hub_location_id: Vector2 позиции объекта}.
func room_hub_points() -> Dictionary:
	var result := {}
	for raw_item in (_room.get("objects", []) as Array):
		if typeof(raw_item) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = raw_item
		var hub_id := String(item.get("hub_location_id", "")).strip_edges()
		if hub_id.is_empty():
			continue
		result[hub_id] = item.get("position", Vector2.ZERO) as Vector2
	return result

## Этап N2: точки хаба текущей комнаты с подписями для кликабельных маркеров
## (навигация без ручного управления): [{hub_location_id, name, position}].
func room_hub_markers() -> Array:
	var result: Array = []
	for raw_item in (_room.get("objects", []) as Array):
		if typeof(raw_item) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = raw_item
		var hub_id := String(item.get("hub_location_id", "")).strip_edges()
		if hub_id.is_empty():
			continue
		var marker_name := String(item.get("name", "")).strip_edges()
		if marker_name.is_empty():
			marker_name = hub_id
		result.append({
			"hub_location_id": hub_id,
			"name": marker_name,
			"position": item.get("position", Vector2.ZERO) as Vector2,
		})
	return result

func _ensure_actor_bubble_layer() -> void:
	if _actor_bubble_layer != null and is_instance_valid(_actor_bubble_layer):
		return
	_actor_bubble_layer = ActorBubbleLayer.new()
	_actor_bubble_layer.name = "ActorBubbles"
	add_child(_actor_bubble_layer)

func _clear_actor_nodes() -> void:
	_actors_built = false
	for entry in _actor_entries:
		var node: Variant = (entry as Dictionary).get("node", null)
		if node != null and is_instance_valid(node):
			if (node as Node).get_parent() != null:
				(node as Node).get_parent().remove_child(node)
			(node as Node).queue_free()
	_actor_entries.clear()
	_active_bubbles.clear()
	_sync_bubble_layer()

func _rebuild_actors() -> void:
	_clear_actor_nodes()
	if not is_inside_tree():
		return
	var entities := entities_root()
	if entities == null:
		return
	_ensure_actor_bubble_layer()
	var points := room_hub_points()
	if points.is_empty():
		_actors_built = true
		return
	var occupancy: Array = []
	for raw_actor in (hub_actors_payload.get("actors", []) as Array):
		if typeof(raw_actor) != TYPE_DICTIONARY:
			continue
		var actor: Dictionary = raw_actor
		var location_id := String(actor.get("location_id", "")).strip_edges()
		if not points.has(location_id):
			continue
		var anchor := _pick_actor_anchor(actor, points[location_id] as Vector2, points, occupancy)
		if anchor == Vector2.INF:
			continue
		occupancy.append(anchor)
		var entry := _build_actor_entry(actor, location_id, anchor)
		if entry.is_empty():
			continue
		var node: Node2D = Node2D.new()
		node.name = "Actor_%s_%s" % [String(entry.get("kind", "")), String(entry.get("id", ""))]
		node.position = anchor
		var sprite := AnimatedSprite2D.new()
		sprite.name = "Sprite"
		sprite.centered = true
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		sprite.sprite_frames = _actor_frames_for(String(entry.get("kind", "")), actor)
		sprite.offset = Vector2(FALLBACK_FRAME_SIZE.x * 0.5 - FALLBACK_ANCHOR.x, FALLBACK_FRAME_SIZE.y * 0.5 - FALLBACK_ANCHOR.y)
		if sprite.sprite_frames != null and sprite.sprite_frames.has_animation("idle"):
			sprite.play("idle")
		node.add_child(sprite)
		entities.add_child(node)
		entry["node"] = node
		entry["sprite"] = sprite
		_actor_entries.append(entry)
	_actors_built = true
	_apply_actor_positions()

func _pick_actor_anchor(actor: Dictionary, hub_position: Vector2, points: Dictionary, occupancy: Array) -> Vector2:
	var actor_id := String(actor.get("id", ""))
	var count := ACTOR_HUB_OFFSETS.size()
	var start := 0
	if not actor_id.is_empty():
		start = _actor_hash(actor_id) % count
	for step in range(count):
		var offset: Vector2 = ACTOR_HUB_OFFSETS[(start + step) % count]
		var candidate := hub_position + offset
		if not _actor_spot_free(candidate, hub_position, points, occupancy):
			continue
		return candidate
	return Vector2.INF

func _actor_spot_free(candidate: Vector2, hub_position: Vector2, points: Dictionary, occupancy: Array, min_hub_distance: float = 18.0) -> bool:
	if candidate.distance_to(hub_position) < min_hub_distance:
		return false
	var bounds: Rect2 = _room.get("bounds_px", Rect2())
	var foot := Rect2(candidate.x - 6.0, candidate.y - 10.0, 12.0, 10.0)
	if not bounds.encloses(foot):
		return false
	for raw_solid in (_room.get("solids", []) as Array):
		if foot.intersects(raw_solid as Rect2):
			return false
	for raw_point_id in points.keys():
		var other_point: Vector2 = points[raw_point_id] as Vector2
		if candidate.distance_to(other_point) < 14.0:
			return false
	for raw_used in occupancy:
		if candidate.distance_to(raw_used as Vector2) < 16.0:
			return false
	return true

func _actor_hash(text: String) -> int:
	var h := 2166136261
	for index in range(text.length()):
		h = h ^ text.unicode_at(index)
		h = (h * 16777619) & 0xFFFFFFFF
	return h & 0xFFFFFFFF

func _build_actor_entry(actor: Dictionary, location_id: String, anchor: Vector2) -> Dictionary:
	var kind := String(actor.get("kind", "citizen")).strip_edges()
	if kind != "hero" and kind != "citizen":
		kind = "citizen"
	var actor_id := String(actor.get("id", "")).strip_edges()
	if actor_id.is_empty():
		return {}
	var actor_name := String(actor.get("name", "")).strip_edges()
	if actor_name.is_empty():
		actor_name = actor_id
	var key := "%s|%s" % [kind, actor_id]
	var entry := {
		"key": key,
		"kind": kind,
		"id": actor_id,
		"name": actor_name,
		"class": String(actor.get("class", "")).strip_edges(),
		"rarity": String(actor.get("rarity", "")).strip_edges(),
		"profession_id": String(actor.get("profession_id", "")).strip_edges(),
		"profession_name": String(actor.get("profession_name", "")).strip_edges(),
		"icon": String(actor.get("icon", "")).strip_edges(),
		"activity": String(actor.get("activity", "")).strip_edges(),
		"quote": String(actor.get("quote", "")).strip_edges(),
		"mood": clampi(int(actor.get("mood", 60)), 0, 100),
		"location_id": location_id,
		"anchor": anchor,
		"position": anchor,
		"node": null,
		"sprite": null,
		"patrol": false,
		"moving": false,
		"flip": false,
		"phase_offset": float(_actor_hash(actor_id + "|phase") % 1000) / 1000.0 * 3.0,
	}
	var half := ACTOR_PATROL_HALF_SPAN
	var points := room_hub_points()
	if _actor_spot_free(anchor + Vector2(-half, 0.0), anchor, points, [], 0.0) and _actor_spot_free(anchor + Vector2(half, 0.0), anchor, points, [], 0.0):
		entry["patrol"] = true
	return entry

func _profession_kind(profession_id: String, icon: String) -> String:
	var source := profession_id.strip_edges().to_lower()
	if source.is_empty():
		source = icon.strip_edges().to_lower()
	if source.begins_with("prof_"):
		source = source.substr(5)
	return source

func _actor_frames_for(kind: String, actor: Dictionary) -> SpriteFrames:
	var frames := SpriteFrames.new()
	if frames.has_animation("default"):
		frames.remove_animation("default")
	frames.add_animation("idle")
	frames.set_animation_speed("idle", 3.0)
	frames.set_animation_loop("idle", true)
	frames.add_animation("walk")
	frames.set_animation_speed("walk", 7.0)
	frames.set_animation_loop("walk", true)
	if kind == "hero":
		var tint := _fallback_tint_for(String(actor.get("id", "")))
		frames.add_frame("idle", _fallback_frame(false, tint, 0))
		frames.add_frame("idle", _fallback_frame(false, tint, 1))
		frames.add_frame("walk", _fallback_frame(true, tint, 0))
		frames.add_frame("walk", _fallback_frame(true, tint, 1))
		return frames
	var prof_kind := _profession_kind(String(actor.get("profession_id", "")), String(actor.get("icon", "")))
	var palette: Dictionary = CITIZEN_ACTOR_PALETTES.get(prof_kind, CITIZEN_ACTOR_FALLBACK_PALETTE)
	var rarity := String(actor.get("rarity", "N")).strip_edges().to_upper()
	for phase in range(2):
		frames.add_frame("idle", _citizen_actor_frame(prof_kind, palette, rarity, false, phase))
		frames.add_frame("walk", _citizen_actor_frame(prof_kind, palette, rarity, true, phase))
	return frames

func _citizen_actor_frame(prof_kind: String, palette: Dictionary, rarity: String, walking: bool, phase: int) -> ImageTexture:
	var image := Image.create(FALLBACK_FRAME_SIZE.x, FALLBACK_FRAME_SIZE.y, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	var outline := Color("17211c")
	var skin := Color("d8a878")
	var primary: Color = palette.get("primary", Color("6a727e"))
	var accent: Color = palette.get("accent", Color("f0bf4a"))
	var dark: Color = palette.get("dark", Color("17211c"))
	# Тень под ногами.
	for x in range(5, 19):
		image.set_pixel(x, 31, Color(0.04, 0.06, 0.08, 0.45))
	# Ноги/обувь.
	var left_lift := 1 if (walking and phase == 0) else 0
	var right_lift := 1 if (walking and phase == 1) else 0
	for y in range(25, 31):
		for x in range(7, 11):
			if y < 29 + left_lift:
				image.set_pixel(x, y, dark if y < 27 else outline)
		for x in range(13, 17):
			if y < 29 + right_lift:
				image.set_pixel(x, y, dark if y < 27 else outline)
	# Торс/фартук.
	for y in range(13, 26):
		var bob := 1 if (not walking and phase == 1 and y < 20) else 0
		for x in range(5 + bob, 19 - bob):
			var color := primary
			if x >= 9 and x <= 14 and y >= 14 and y <= 24:
				color = accent
			if x == 5 + bob or x == 18 - bob or y == 13 or y == 25:
				color = outline
			image.set_pixel(x, y, color)
	# Пояс и руки.
	for x in range(6, 18):
		image.set_pixel(x, 21, dark)
	image.set_pixel(4, 17, primary)
	image.set_pixel(4, 18, skin)
	image.set_pixel(19, 17, primary)
	image.set_pixel(19, 18, skin)
	# Голова.
	for y in range(5, 13):
		for x in range(8, 16):
			var color := skin
			if x == 8 or x == 15 or y == 5 or y == 12:
				color = outline
			image.set_pixel(x, y, color)
	image.set_pixel(10, 9, outline)
	image.set_pixel(13, 9, outline)
	# Головной убор по профессии.
	match prof_kind:
		"cook":
			for x in range(8, 16):
				for y in range(2, 6):
					image.set_pixel(x, y, Color("f2ecd8") if y > 2 else outline)
		"blacksmith":
			for x in range(8, 16):
				image.set_pixel(x, 5, dark)
				image.set_pixel(x, 6, outline)
		"herbalist":
			for x in range(9, 15):
				image.set_pixel(x, 4, accent)
			image.set_pixel(11, 3, accent)
		"merchant":
			for x in range(8, 16):
				image.set_pixel(x, 4, accent)
				image.set_pixel(x, 5, dark)
		"carpenter":
			for x in range(9, 15):
				image.set_pixel(x, 4, primary)
				image.set_pixel(x, 5, dark)
		"storyteller":
			for x in range(7, 17):
				image.set_pixel(x, 4, primary)
			image.set_pixel(7, 5, primary)
			image.set_pixel(16, 5, primary)
		_:
			for x in range(9, 15):
				image.set_pixel(x, 4, dark)
	if rarity == "R":
		image.set_pixel(19, 10, accent)
		image.set_pixel(20, 10, accent)
	return ImageTexture.create_from_image(image)

func _actor_state_position(entry: Dictionary, time: float) -> Vector2:
	var anchor: Vector2 = entry.get("anchor", Vector2.ZERO) as Vector2
	if not bool(entry.get("patrol", false)):
		return anchor
	var span := ACTOR_PATROL_HALF_SPAN
	var period := 4.0 * span / ACTOR_PATROL_SPEED
	var phase_time := fmod(time + float(entry.get("phase_offset", 0.0)), period)
	if phase_time < 0.0:
		phase_time += period
	var half_period := period * 0.5
	if phase_time < half_period:
		return Vector2(anchor.x - span + ACTOR_PATROL_SPEED * phase_time, anchor.y)
	return Vector2(anchor.x + span - ACTOR_PATROL_SPEED * (phase_time - half_period), anchor.y)

func _apply_actor_positions() -> void:
	for raw_entry in _actor_entries:
		var entry: Dictionary = raw_entry
		var node: Variant = entry.get("node", null)
		var sprite: Variant = entry.get("sprite", null)
		var pos := _actor_state_position(entry, _actor_time)
		var previous: Vector2 = entry.get("position", pos) as Vector2
		var moving := bool(entry.get("patrol", false)) and absf(pos.x - previous.x) > 0.0001
		entry["position"] = pos
		entry["moving"] = moving
		if node != null and is_instance_valid(node):
			(node as Node2D).position = pos
		if sprite != null and is_instance_valid(sprite) and (sprite as AnimatedSprite2D).sprite_frames != null:
			var anim_sprite: AnimatedSprite2D = sprite
			var target := "walk" if moving else "idle"
			if anim_sprite.animation != target and anim_sprite.sprite_frames.has_animation(target):
				anim_sprite.play(target)
			if bool(entry.get("patrol", false)):
				var anchor: Vector2 = entry.get("anchor", Vector2.ZERO) as Vector2
				anim_sprite.flip_h = pos.x < anchor.x - 0.01
		if _active_bubbles.is_empty():
			continue
		for raw_bubble in _active_bubbles:
			if typeof(raw_bubble) == TYPE_DICTIONARY and String((raw_bubble as Dictionary).get("key", "")) == String(entry.get("key", "")):
				(raw_bubble as Dictionary)["anchor"] = pos + Vector2(0.0, -34.0)
				break
	_sync_bubble_layer()

## Продвигает детерминированную анимацию/патрулирование актёров и время жизни
## реплик. Принимает только конечные положительные значения.
func advance_actors(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0:
		return
	_actor_time += delta
	_auto_bubble_timer += delta
	_apply_actor_positions()
	for raw_bubble in _active_bubbles:
		if typeof(raw_bubble) == TYPE_DICTIONARY:
			(raw_bubble as Dictionary)["remaining"] = float((raw_bubble as Dictionary).get("remaining", 0.0)) - delta
	_active_bubbles = _active_bubbles.filter(func(item: Variant) -> bool: return typeof(item) == TYPE_DICTIONARY and float((item as Dictionary).get("remaining", 0.0)) > 0.0)
	if _auto_bubble_timer >= ACTOR_AUTO_BUBBLE_INTERVAL and not _actor_entries.is_empty():
		_auto_bubble_timer = 0.0
		_show_next_auto_bubble()
	_sync_bubble_layer()

func _show_next_auto_bubble() -> void:
	if _actor_entries.is_empty():
		return
	var count := _actor_entries.size()
	for step in range(count):
		var index := (_auto_bubble_index + step) % count
		var entry: Dictionary = _actor_entries[index]
		var quote := String(entry.get("quote", "")).strip_edges()
		if quote.is_empty():
			continue
		_auto_bubble_index = (index + 1) % count
		show_actor_bubble(String(entry.get("key", "")), quote, ACTOR_BUBBLE_TTL)
		return

func _sync_bubble_layer() -> void:
	if _actor_bubble_layer == null or not is_instance_valid(_actor_bubble_layer):
		return
	var rect_bounds: Rect2 = _room.get("bounds_px", Rect2(0.0, 0.0, 640.0, 360.0))
	# Пузыри держим в видимой области камеры (чтобы не уезжали за экран/под HUD).
	var view_bounds := rect_bounds
	var camera := camera_node()
	if camera != null and camera.position != Vector2.ZERO:
		var camera_rect := Rect2(camera.position - WORLD_VIEW_HALF, WORLD_VIEW_HALF * 2.0)
		if camera_rect.intersects(rect_bounds):
			view_bounds = camera_rect.intersection(rect_bounds)
		else:
			view_bounds = camera_rect
	var prepared: Array = []
	var stack_shift := 0.0
	# Нижний отступ — под подсказки HUD, верхний — под строку заголовка/кнопку «Назад».
	var top_inset := 30.0
	var bottom_inset := 30.0
	var box_size := Vector2(116.0, 56.0)
	for raw_bubble in _active_bubbles:
		if typeof(raw_bubble) != TYPE_DICTIONARY:
			continue
		var bubble: Dictionary = raw_bubble
		var anchor: Vector2 = bubble.get("anchor", Vector2.ZERO) as Vector2
		var box := Rect2(anchor.x - box_size.x * 0.5, anchor.y - 34.0 - stack_shift, box_size.x, box_size.y)
		var min_x := view_bounds.position.x + 4.0
		var max_x := maxf(min_x, view_bounds.end.x - box.size.x - 4.0)
		var min_y := view_bounds.position.y + top_inset
		var max_y := maxf(min_y, view_bounds.end.y - box.size.y - bottom_inset)
		box.position.x = clampf(box.position.x, min_x, max_x)
		box.position.y = clampf(box.position.y, min_y, max_y)
		# Не накладываем пузыри друг на друга при клампинге у края: сдвигаем вниз.
		for raw_other in prepared:
			var other_rect: Rect2 = (raw_other as Dictionary).get("rect", Rect2()) as Rect2
			if box.intersects(other_rect):
				box.position.y = minf(max_y, other_rect.end.y + 2.0)
		stack_shift += box_size.y + 2.0
		var copy := bubble.duplicate(true)
		copy["rect"] = box
		prepared.append(copy)
	# Перерисовываем слой только при изменении (иначе лишние queue_redraw каждый кадр).
	var layer_signature := str(prepared)
	if layer_signature == _last_bubble_signature:
		return
	_last_bubble_signature = layer_signature
	_actor_bubble_layer.set_bubbles(prepared)

func _find_actor_entry(key_or_id: String) -> Dictionary:
	var wanted := key_or_id.strip_edges()
	if wanted.is_empty():
		return {}
	for raw_entry in _actor_entries:
		var entry: Dictionary = raw_entry
		if String(entry.get("key", "")) == wanted or String(entry.get("id", "")) == wanted:
			return entry
	return {}

func _mood_label(mood: int) -> String:
	var value := clampi(mood, 0, 100)
	var label := String(ACTOR_MOOD_LABELS[0])
	for index in range(ACTOR_MOOD_THRESHOLDS.size()):
		if value >= int(ACTOR_MOOD_THRESHOLDS[index]):
			label = String(ACTOR_MOOD_LABELS[index])
	return label

func _actor_header(entry: Dictionary) -> String:
	var role := String(entry.get("profession_name", "")).strip_edges()
	if role.is_empty():
		role = String(entry.get("class", "")).strip_edges()
	if role.is_empty():
		role = "Житель" if String(entry.get("kind", "")) == "citizen" else "Герой"
	return "%s · %s · настроение: %s" % [String(entry.get("name", "")), role, _mood_label(int(entry.get("mood", 60)))]

## Показывает всплывающую реплику над актёром (не более ACTOR_MAX_BUBBLES).
## Пустой текст — реплика актёра из расписания (`quote`).
func show_actor_bubble(key_or_id: String, text: String = "", ttl: float = ACTOR_BUBBLE_TTL) -> bool:
	var entry := _find_actor_entry(key_or_id)
	if entry.is_empty():
		return false
	var line := text.strip_edges()
	if line.is_empty():
		line = String(entry.get("quote", "")).strip_edges()
	if line.is_empty():
		return false
	if line.length() > ACTOR_BUBBLE_MAX_TEXT:
		line = line.substr(0, ACTOR_BUBBLE_MAX_TEXT - 1) + "…"
	var key := String(entry.get("key", ""))
	var lifetime := ttl if is_finite(ttl) and ttl > 0.0 else ACTOR_BUBBLE_TTL
	var position_now: Vector2 = entry.get("position", entry.get("anchor", Vector2.ZERO)) as Vector2
	var bubble := {
		"key": key,
		"header": _actor_header(entry),
		"text": line,
		"remaining": lifetime,
		"ttl": lifetime,
		"anchor": position_now + Vector2(0.0, -34.0),
	}
	var replaced := false
	for index in range(_active_bubbles.size()):
		if typeof(_active_bubbles[index]) == TYPE_DICTIONARY and String((_active_bubbles[index] as Dictionary).get("key", "")) == key:
			_active_bubbles[index] = bubble
			replaced = true
			break
	if not replaced:
		_active_bubbles.append(bubble)
	while _active_bubbles.size() > ACTOR_MAX_BUBBLES:
		_active_bubbles.pop_front()
	_sync_bubble_layer()
	return true

## Реплики событий «Дня гильдии» над актёрами текущей комнаты (события отчёта:
## `citizen_id`/`hero_id` + `text`). Не более ACTOR_MAX_BUBBLES.
func show_day_bubbles(raw_events: Variant) -> int:
	if typeof(raw_events) != TYPE_ARRAY:
		return 0
	var shown := 0
	for raw_event in (raw_events as Array):
		if shown >= ACTOR_MAX_BUBBLES:
			break
		if typeof(raw_event) != TYPE_DICTIONARY:
			continue
		var event: Dictionary = raw_event
		var text := String(event.get("text", "")).strip_edges()
		if text.is_empty():
			continue
		var key := ""
		var citizen_id := String(event.get("citizen_id", "")).strip_edges()
		var hero_id := String(event.get("hero_id", "")).strip_edges()
		if not citizen_id.is_empty():
			key = "citizen|%s" % citizen_id
		elif not hero_id.is_empty():
			key = "hero|%s" % hero_id
		if key.is_empty():
			continue
		if show_actor_bubble(key, text, ACTOR_BUBBLE_TTL):
			shown += 1
	return shown

func clear_actor_bubbles() -> void:
	_active_bubbles.clear()
	_sync_bubble_layer()

func active_actor_bubbles() -> Array:
	var result: Array = []
	for raw_bubble in _active_bubbles:
		if typeof(raw_bubble) == TYPE_DICTIONARY:
			result.append((raw_bubble as Dictionary).duplicate(true))
	return result

## Сводка актёров текущей комнаты (для тестов/UI): без узлов.
func actor_entries() -> Array:
	var result: Array = []
	for raw_entry in _actor_entries:
		var entry: Dictionary = raw_entry
		result.append({
			"key": String(entry.get("key", "")),
			"kind": String(entry.get("kind", "")),
			"id": String(entry.get("id", "")),
			"name": String(entry.get("name", "")),
			"profession_id": String(entry.get("profession_id", "")),
			"location_id": String(entry.get("location_id", "")),
			"activity": String(entry.get("activity", "")),
			"quote": String(entry.get("quote", "")),
			"mood": int(entry.get("mood", 60)),
			"position": entry.get("position", Vector2.ZERO),
			"anchor": entry.get("anchor", Vector2.ZERO),
			"moving": bool(entry.get("moving", false)),
			"patrol": bool(entry.get("patrol", false)),
		})
	return result

## Ближайший актёр в радиусе (для подсказки/разговора по E). {} — никого.
func nearest_actor(point: Vector2, max_distance: float = ACTOR_TALK_RANGE) -> Dictionary:
	if not is_finite(point.x) or not is_finite(point.y) or max_distance <= 0.0:
		return {}
	var best := {}
	var best_distance := max_distance
	for raw_entry in _actor_entries:
		var entry: Dictionary = raw_entry
		var position_now: Vector2 = entry.get("position", entry.get("anchor", Vector2.ZERO)) as Vector2
		var distance := point.distance_to(position_now)
		if distance > best_distance + 0.0001:
			continue
		if not best.is_empty() and distance > float(best.get("distance", best_distance)) + 0.0001:
			continue
		best = {
			"key": String(entry.get("key", "")),
			"id": String(entry.get("id", "")),
			"kind": String(entry.get("kind", "")),
			"name": String(entry.get("name", "")),
			"quote": String(entry.get("quote", "")),
			"mood": int(entry.get("mood", 60)),
			"activity": String(entry.get("activity", "")),
			"profession_name": String(entry.get("profession_name", "")),
			"class": String(entry.get("class", "")),
			"header": _actor_header(entry),
			"distance": distance,
		}
		best_distance = distance
	return best

func actor_talk_text(actor_key: String) -> String:
	var entry := _find_actor_entry(actor_key)
	if entry.is_empty():
		return ""
	var quote := String(entry.get("quote", "")).strip_edges()
	if quote.is_empty():
		quote = "…"
	return "%s\n«%s»" % [_actor_header(entry), quote]
