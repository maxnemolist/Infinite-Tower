extends RefCounted
## FloorContentLoader — загрузчик и валидатор пространственного мира (этап 2A):
## локации/этажи (content/floors/<floor_id>/) и окружения (content/environments/).
## Слой: Infrastructure (Content System); данные читает только через ContentRegistry
## (пути строятся от registry.base_dir) и возвращает нормализованную модель для
## домена Exploration и сцены мира. docs/WORLD_EXPLORATION.md, docs/CONTENT_ARCHITECTURE.md §5.
##
## Структура floor_id:
##   floor.json — kind (location/tower_floor), type, name, difficulty, links, config, rooms, entry_point
##   map/map.json — каркас карты (tile_size, tileset_ref, rooms, entry)
##   rooms/<room_id>.json — слои тайлов, коллизии, спавны, переходы, объекты, NPC, триггеры
##   objects/<object_id>.json — определения интерактивных объектов
##   npcs/<npc_id>.json — определения NPC (реплики-заглушки, расписание)
##   encounters/<id>.json, rewards/<id>.json — схемы этапа 4 (в 2A не используются лагерем)
##
## Ошибки — структурированные словари {code, kind, id, file, field, message, hint}.

const SUPPORTED_SCHEMA_VERSION := 1
const TILE_SIZE := 16
const MAX_ROOM_TILES := 128
const ALLOWED_FLOOR_KINDS := ["location", "tower_floor"]
const ALLOWED_FLOOR_TYPES := ["camp", "town", "wild", "tower_floor", "ruins", "dungeon"]
const ALLOWED_ROOM_KINDS := ["open", "room", "dungeon", "treasure", "puzzle", "story", "arena", "secret"]
const ALLOWED_OBJECT_TYPES := ["door", "chest", "lever", "trap", "mechanism", "breakable", "interactable", "note", "campfire", "gate", "building"]
# Этап 7a: пространственный хаб — радиус взаимодействия как у ExplorationService.
const HUB_INTERACT_RANGE_PX := 40.0
const ALLOWED_OBJECT_ACTIONS := ["open", "unlock", "activate", "pickup", "read", "break", "toggle", "inspect", "rest", "talk", "enter"]
const ALLOWED_NPC_KINDS := ["npc", "hero", "ally", "creature_talk"]
const ALLOWED_TRIGGER_KINDS := ["encounter", "story", "secret", "trap"]
const ALLOWED_REWARD_KINDS := ["floor_clear", "chest", "encounter", "puzzle", "secret"]
const ALLOWED_REWARD_ITEM_CATEGORIES := ["loot", "crystal", "book", "equipment"]
const ALLOWED_CREATURE_REF_PREFIX := "creatures/"
const ALLOWED_EXIT_KINDS := ["zone", "door", "stairs", "portal"]
const PLAYER_HALF_WIDTH := 6.0
const PLAYER_COLLIDER_HEIGHT := 10.0
const MAX_JSON_FILE_BYTES := 8 * 1024 * 1024

## Загружает нормализованную модель локации/этажа.
## Возвращает {ok, errors, model}; model пуста при ошибках.
func load_floor(registry, floor_id_value: String, opts: Dictionary = {}) -> Dictionary:
	var floor_id := floor_id_value.strip_edges()
	var check_files := bool(opts.get("check_files", true))
	var errors: Array = []
	if registry == null or not registry.has_method("get_entity"):
		errors.append(_err("bad_registry", "floors", floor_id, "", "", "ContentRegistry недоступен", ""))
		return {"ok": false, "errors": errors, "model": {}}
	if floor_id.is_empty() or not registry.has("floors", floor_id):
		errors.append(_err("unknown_ref", "floors", floor_id, "", "id", "Локация 'floors/%s' не найдена в индексе floors" % floor_id, "Добавьте запись в content/floors/index.json"))
		return {"ok": false, "errors": errors, "model": {}}
	var read_errors_before: int = (registry.errors() as Array).size() if registry.has_method("errors") else 0
	var entity: Dictionary = registry.get_entity("floors", floor_id)
	if entity.is_empty():
		if registry.has_method("errors"):
			var all_errors: Array = registry.errors()
			for index in range(read_errors_before, all_errors.size()):
				if typeof(all_errors[index]) == TYPE_DICTIONARY:
					errors.append((all_errors[index] as Dictionary).duplicate(true))
		if errors.is_empty():
			errors.append(_err("file_not_found", "floors", floor_id, str(registry.base_dir).path_join("floors").path_join(floor_id).path_join("floor.json"), "", "Не удалось прочитать floor.json для '%s'" % floor_id, "Проверьте файл и индекс floors"))
		return {"ok": false, "errors": errors, "model": {}}
	return _load_floor_impl(registry, floor_id, entity, check_files)

## Загружает нормализованную модель окружения (тайлсет + спрайты).
func load_environment(registry, env_id_value: String, opts: Dictionary = {}) -> Dictionary:
	var env_id := env_id_value.strip_edges()
	var check_files := bool(opts.get("check_files", true))
	var errors: Array = []
	if registry == null or env_id.is_empty() or not registry.has("environments", env_id):
		errors.append(_err("unknown_ref", "environments", env_id, "", "id", "Окружение 'environments/%s' не найдено в индексе environments" % env_id, "Добавьте запись в content/environments/index.json"))
		return {"ok": false, "errors": errors, "model": {}}
	var env_read_before: int = (registry.errors() as Array).size() if registry != null and registry.has_method("errors") else 0
	var entity: Dictionary = registry.get_entity("environments", env_id)
	if entity.is_empty():
		var env_errors: Array = []
		if registry.has_method("errors"):
			var env_all: Array = registry.errors()
			for index in range(env_read_before, env_all.size()):
				if typeof(env_all[index]) == TYPE_DICTIONARY:
					env_errors.append((env_all[index] as Dictionary).duplicate(true))
		if env_errors.is_empty():
			env_errors.append(_err("file_not_found", "environments", env_id, "", "", "Не удалось прочитать окружение '%s'" % env_id, ""))
		return {"ok": false, "errors": env_errors, "model": {}}
	var result := _build_environment(registry, env_id, entity, check_files)
	return {"ok": bool(result["ok"]), "errors": result["errors"], "model": result["model"]}

## Валидатор вида "floors" для ContentRegistry.validate_all().
func validate_floor_entity(registry, _kind: String, id: String, entity: Dictionary) -> Array:
	var result := _load_floor_impl(registry, id, entity, true)
	return result["errors"]

## Валидатор вида "environments" для ContentRegistry.validate_all().
func validate_environment_entity(registry, _kind: String, id: String, entity: Dictionary) -> Array:
	var result := _build_environment(registry, id, entity, true)
	return result["errors"]

## Полная проверка всех окружений и локаций (CLI/тесты): ошибки структурированы.
func validate_world(registry) -> Array:
	var errors: Array = []
	if registry == null:
		return errors
	for raw_id in registry.list_ids("environments"):
		var env_id := String(raw_id)
		var env_entity: Dictionary = registry.get_entity("environments", env_id)
		if env_entity.is_empty():
			errors.append(_err("file_not_found", "environments", env_id, "", "", "Не удалось прочитать окружение '%s'" % env_id, ""))
			continue
		errors.append_array(validate_environment_entity(registry, "environments", env_id, env_entity))
	for raw_id in registry.list_ids("floors"):
		var floor_id := String(raw_id)
		var floor_entity: Dictionary = registry.get_entity("floors", floor_id)
		if floor_entity.is_empty():
			errors.append(_err("file_not_found", "floors", floor_id, "", "", "Не удалось прочитать floor.json для '%s'" % floor_id, ""))
			continue
		errors.append_array(validate_floor_entity(registry, "floors", floor_id, floor_entity))
	return errors

# --- Реализация загрузки локации ------------------------------------------------

func _load_floor_impl(registry, floor_id: String, entity: Dictionary, check_files: bool) -> Dictionary:
	var errors: Array = []
	var base_dir := String(registry.base_dir).trim_suffix("/")
	var floor_file := base_dir.path_join("floors").path_join(floor_id).path_join("floor.json")
	_check_schema(entity, "floors", floor_id, floor_file, errors)
	if _text(entity, "id", "").strip_edges() != floor_id:
		errors.append(_err("bad_id", "floors", floor_id, floor_file, "id", "id floor.json '%s' не совпадает с '%s'" % [_text(entity, "id", ""), floor_id], ""))
	_require_text(entity, "name", "floors", floor_id, floor_file, errors)
	_require_text(entity, "description", "floors", floor_id, floor_file, errors)
	var floor_kind := _text(entity, "kind", "").strip_edges()
	if not ALLOWED_FLOOR_KINDS.has(floor_kind):
		errors.append(_err("bad_type", "floors", floor_id, floor_file, "kind", "Недопустимый kind локации '%s' (ожидается %s)" % [floor_kind, str(ALLOWED_FLOOR_KINDS)], ""))
	var floor_type := _text(entity, "type", "").strip_edges()
	if not ALLOWED_FLOOR_TYPES.has(floor_type):
		errors.append(_err("bad_type", "floors", floor_id, floor_file, "type", "Недопустимый type локации '%s' (ожидается %s)" % [floor_type, str(ALLOWED_FLOOR_TYPES)], ""))
	# config
	var config := {}
	if not entity.has("config"):
		errors.append(_err("missing_field", "floors", floor_id, floor_file, "config", "В floor.json отсутствует config", "Укажите config.environment_ref, tile_size и scene"))
	elif typeof(entity.get("config")) != TYPE_DICTIONARY:
		errors.append(_err("bad_type", "floors", floor_id, floor_file, "config", "config должен быть объектом", "Укажите config.environment_ref, tile_size и scene"))
	else:
		config = entity.get("config") as Dictionary
		if config.is_empty():
			errors.append(_err("missing_field", "floors", floor_id, floor_file, "config", "config пуст", "Укажите config.environment_ref, tile_size и scene"))
	# difficulty (опционально, обратно-совместимо: старые floor.json без блока допустимы).
	var difficulty := {}
	if entity.has("difficulty") and entity.get("difficulty") != null:
		if typeof(entity.get("difficulty")) != TYPE_DICTIONARY:
			errors.append(_err("bad_type", "floors", floor_id, floor_file, "difficulty", "difficulty должен быть объектом", ""))
		else:
			difficulty = entity.get("difficulty") as Dictionary
			_validate_difficulty(floor_id, floor_file, difficulty, errors)
	# links (опционально): parent/previous/next/exits.
	var links := {}
	if entity.has("links") and typeof(entity.get("links")) != TYPE_DICTIONARY:
		errors.append(_err("bad_type", "floors", floor_id, floor_file, "links", "links должен быть объектом", ""))
	elif entity.has("links"):
		links = entity.get("links") as Dictionary
		for link_key in ["parent_ref", "previous_ref", "next_ref"]:
			if not links.has(link_key) or links.get(link_key) == null:
				continue
			var link_value: Variant = links.get(link_key)
			if typeof(link_value) != TYPE_STRING or not _safe_rel(String(link_value)) or not String(link_value).begins_with("floors/"):
				errors.append(_err("bad_ref", "floors", floor_id, floor_file, "links.%s" % link_key, "Некорректная ссылка локации '%s'" % str(link_value), "Формат: floors/<floor_id>"))
			elif registry != null and not registry.has("floors", _ref_id(String(link_value))):
				errors.append(_err("unknown_ref", "floors", floor_id, floor_file, "links.%s" % link_key, "Локация '%s' не найдена" % String(link_value), "Добавьте локацию в content/floors/index.json"))
	var env_ref := _text(config, "environment_ref", "").strip_edges()
	var env_model := {}
	var env_tiles := {}
	if env_ref.is_empty():
		errors.append(_err("missing_field", "floors", floor_id, floor_file, "config.environment_ref", "Не указано окружение (config.environment_ref)", "Ссылка вида environments/<env_id>"))
	else:
		var env_id := _ref_id(env_ref)
		if not env_ref.begins_with("environments/") or env_id.is_empty():
			errors.append(_err("bad_ref", "floors", floor_id, floor_file, "config.environment_ref", "Некорректная ссылка окружения '%s'" % env_ref, "Формат: environments/<env_id>"))
		elif not registry.has("environments", env_id):
			errors.append(_err("unknown_ref", "floors", floor_id, floor_file, "config.environment_ref", "Окружение '%s' не найдено" % env_ref, "Добавьте окружение в content/environments/index.json"))
		else:
			var env_entity: Dictionary = registry.get_entity("environments", env_id)
			var env_result := _build_environment(registry, env_id, env_entity, check_files)
			errors.append_array(env_result["errors"])
			if bool(env_result["ok"]):
				env_model = env_result["model"]
				env_tiles = env_model.get("tiles", {})
	var tile_size := int(_num(config.get("tile_size", 0), 0.0))
	if tile_size != TILE_SIZE:
		errors.append(_err("bad_value", "floors", floor_id, floor_file, "config.tile_size", "config.tile_size должен быть %d (получено %d)" % [TILE_SIZE, tile_size], "Пиксельный каркас мира использует тайлы 16 px"))
	var scene_path := _text(config, "scene", "").strip_edges()
	if scene_path.is_empty():
		errors.append(_err("missing_field", "floors", floor_id, floor_file, "config.scene", "Не указана сцена мира (config.scene)", "Укажите res://scenes/world/<location>.tscn"))
	elif not scene_path.begins_with("res://") or scene_path.contains("..") or scene_path.contains("\\"):
		errors.append(_err("bad_value", "floors", floor_id, floor_file, "config.scene", "Некорректный путь сцены мира: '%s'" % scene_path, "Ожидается res:// путь"))
	elif check_files and not ResourceLoader.exists(scene_path):
		errors.append(_err("file_not_found", "floors", floor_id, floor_file, "config.scene", "Сцена мира не найдена: %s" % scene_path, ""))
	# map/map.json
	var map_file := base_dir.path_join("floors").path_join(floor_id).path_join("map").path_join("map.json")
	var map_data := {}
	if not _path_exists(map_file, check_files):
		errors.append(_err("file_not_found", "floors", floor_id, map_file, "", "Отсутствует map/map.json локации", "Создайте map/map.json (каркас карты)"))
	else:
		var map_read := _read_json(map_file)
		if not bool(map_read["ok"]) or typeof(map_read["data"]) != TYPE_DICTIONARY:
			errors.append(_err(String(map_read["code"]), "floors", floor_id, map_file, "", String(map_read["message"]), ""))
		else:
			map_data = map_read["data"]
			_validate_map(registry, floor_id, floor_file, map_file, map_data, env_ref, errors)
	# rooms
	var raw_rooms_list: Variant = entity.get("rooms", null)
	var room_refs: Array = []
	if typeof(raw_rooms_list) != TYPE_ARRAY or (raw_rooms_list as Array).is_empty():
		errors.append(_err("missing_field", "floors", floor_id, floor_file, "rooms", "Список rooms пуст или отсутствует", "Укажите хотя бы одну комнату floors/<floor_id>/rooms/<room_id>"))
	else:
		for raw_ref in (raw_rooms_list as Array):
			if typeof(raw_ref) != TYPE_STRING or not _safe_rel(String(raw_ref)):
				errors.append(_err("bad_ref", "floors", floor_id, floor_file, "rooms", "Некорректная ссылка комнаты '%s'" % str(raw_ref), "Формат: floors/<floor_id>/rooms/<room_id>"))
				continue
			var room_ref := String(raw_ref).strip_edges()
			if not room_ref.begins_with("floors/%s/rooms/" % floor_id):
				errors.append(_err("bad_ref", "floors", floor_id, floor_file, "rooms", "Комната '%s' не принадлежит локации '%s'" % [room_ref, floor_id], "Ожидается floors/%s/rooms/<room_id>" % floor_id))
				continue
			if room_refs.has(room_ref):
				errors.append(_err("duplicate_id", "floors", floor_id, floor_file, "rooms", "Комната '%s' указана дважды" % room_ref, ""))
				continue
			room_refs.append(room_ref)
	# objects / npcs / encounters / rewards на уровне floor (ссылки)
	var floor_objects := _collect_floor_refs(registry, floor_id, floor_file, entity, "objects", "floors/%s/objects/" % floor_id, errors, check_files)
	var floor_npcs := _collect_floor_refs(registry, floor_id, floor_file, entity, "npcs", "floors/%s/npcs/" % floor_id, errors, check_files)
	var floor_encounters := _collect_floor_refs(registry, floor_id, floor_file, entity, "encounters", "floors/%s/encounters/" % floor_id, errors, check_files)
	var floor_rewards := _collect_floor_refs(registry, floor_id, floor_file, entity, "rewards", "floors/%s/rewards/" % floor_id, errors, check_files)
	# Определения объектов/NPC уровня floor валидируются всегда (даже если не размещены в комнатах),
	# затем размещения переиспользуют уже проверенные модели.
	var object_models := {}
	var npc_models := {}
	var encounter_models := {}
	var reward_models := {}
	var env_sprites: Dictionary = env_model.get("sprites", {})
	for raw_ref in floor_objects:
		var def_ref := String(raw_ref)
		var def_id := _ref_id(def_ref)
		if object_models.has(def_id) or not _safe_rel(def_ref):
			continue
		var def_file := base_dir.path_join(def_ref + ".json")
		if not _path_exists(def_file, check_files):
			continue
		var def_read := _read_json(def_file)
		if not bool(def_read["ok"]) or typeof(def_read["data"]) != TYPE_DICTIONARY:
			errors.append(_err(String(def_read["code"]), "floors", floor_id, def_file, "", String(def_read["message"]), ""))
			continue
		object_models[def_id] = _build_object_model(base_dir, floor_id, def_id, def_ref, def_file, def_read["data"], env_sprites, encounter_models, room_refs, check_files, errors)
	for raw_ref in floor_npcs:
		var npc_ref := String(raw_ref)
		var npc_def_id := _ref_id(npc_ref)
		if npc_models.has(npc_def_id) or not _safe_rel(npc_ref):
			continue
		var npc_file := base_dir.path_join(npc_ref + ".json")
		if not _path_exists(npc_file, check_files):
			continue
		var npc_read := _read_json(npc_file)
		if not bool(npc_read["ok"]) or typeof(npc_read["data"]) != TYPE_DICTIONARY:
			errors.append(_err(String(npc_read["code"]), "floors", floor_id, npc_file, "", String(npc_read["message"]), ""))
			continue
		npc_models[npc_def_id] = _build_npc_model(base_dir, floor_id, npc_def_id, npc_ref, npc_file, npc_read["data"], env_sprites, encounter_models, room_refs, check_files, errors)
	# rooms загрузка/валидация
	var room_models := {}
	for raw_ref in room_refs:
		var room_ref := String(raw_ref)
		var room_id := _ref_id(room_ref)
		var room_file := base_dir.path_join(room_ref + ".json")
		if not _path_exists(room_file, check_files):
			errors.append(_err("file_not_found", "floors", floor_id, room_file, "rooms", "Файл комнаты не найден: %s" % room_ref, "Создайте rooms/%s.json" % room_id))
			continue
		var read := _read_json(room_file)
		if not bool(read["ok"]) or typeof(read["data"]) != TYPE_DICTIONARY:
			errors.append(_err(String(read["code"]), "floors", floor_id, room_file, "", String(read["message"]), ""))
			continue
		var room_raw: Dictionary = read["data"]
		var room_model := _validate_and_build_room(registry, base_dir, floor_id, room_id, room_ref, room_file, room_raw, env_model, env_tiles, object_models, npc_models, encounter_models, room_refs, check_files, errors)
		if not room_model.is_empty():
			room_models[room_id] = room_model
	# entry_point
	var entry := {}
	if entity.has("entry_point"):
		if typeof(entity.get("entry_point")) != TYPE_DICTIONARY:
			errors.append(_err("bad_type", "floors", floor_id, floor_file, "entry_point", "entry_point должен быть объектом", ""))
		else:
			entry = entity.get("entry_point") as Dictionary
	var entry_room_ref := _text(entry, "room_ref", "").strip_edges()
	var entry_spawn := _text(entry, "spawn_id", "").strip_edges()
	if entry_room_ref.is_empty() or entry_spawn.is_empty():
		errors.append(_err("missing_field", "floors", floor_id, floor_file, "entry_point", "entry_point должен содержать room_ref и spawn_id", ""))
	elif not room_refs.has(entry_room_ref):
		errors.append(_err("unknown_ref", "floors", floor_id, floor_file, "entry_point.room_ref", "Комната входа '%s' отсутствует в rooms" % entry_room_ref, ""))
	else:
		var entry_room: Dictionary = room_models.get(_ref_id(entry_room_ref), {})
		if not entry_room.is_empty():
			var entry_spawns: Dictionary = entry_room.get("spawns", {})
			if not entry_spawns.has(entry_spawn):
				errors.append(_err("unknown_spawn", "floors", floor_id, floor_file, "entry_point.spawn_id", "Точка входа '%s' не найдена в комнате '%s'" % [entry_spawn, entry_room_ref], "Добавьте спавн в room.spawns"))
	# Сверка map/map.json с floor.json (rooms и entry) после разбора ссылок.
	if not map_data.is_empty():
		_validate_map_consistency(floor_id, map_file, map_data, room_refs, entry_room_ref, entry_spawn, errors)
	# cross-room exits: проверка целей после загрузки всех комнат
	for room_id in room_models.keys():
		var room: Dictionary = room_models[room_id]
		for raw_exit in (room.get("exits", []) as Array):
			var exit: Dictionary = raw_exit
			var to_room_ref := _text(exit, "to_room_ref", "")
			var to_spawn_id := _text(exit, "to_spawn_id", "")
			var to_floor_ref := _text(exit, "to_floor_ref", "")
			if not to_room_ref.is_empty():
				if not room_refs.has(to_room_ref):
					errors.append(_err("unknown_ref", "floors", floor_id, _room_file(base_dir, floor_id, room_id), "exits.%s.to_room_ref" % _text(exit, "id", ""), "Переход '%s' ведёт в несуществующую комнату '%s'" % [_text(exit, "id", ""), to_room_ref], "Проверьте rooms[] в floor.json"))
				else:
					var target_room: Dictionary = room_models.get(_ref_id(to_room_ref), {})
					if not target_room.is_empty():
						var target_spawns: Dictionary = target_room.get("spawns", {})
						if not target_spawns.has(to_spawn_id):
							errors.append(_err("unknown_spawn", "floors", floor_id, _room_file(base_dir, floor_id, room_id), "exits.%s.to_spawn_id" % _text(exit, "id", ""), "Переход '%s' ведёт на несуществующий спавн '%s' комнаты '%s'" % [_text(exit, "id", ""), to_spawn_id, to_room_ref], "Добавьте спавн в целевую комнату"))
			elif not to_floor_ref.is_empty():
				if not to_floor_ref.begins_with("floors/") or not registry.has("floors", _ref_id(to_floor_ref)):
					errors.append(_err("unknown_ref", "floors", floor_id, _room_file(base_dir, floor_id, room_id), "exits.%s.to_floor_ref" % _text(exit, "id", ""), "Переход '%s' ведёт в несуществующую локацию '%s'" % [_text(exit, "id", ""), to_floor_ref], "Создайте floor.json целевой локации"))
				elif not to_spawn_id.is_empty() and not _cross_floor_spawn_exists(registry, base_dir, to_floor_ref, to_spawn_id, check_files):
					errors.append(_err("unknown_spawn", "floors", floor_id, _room_file(base_dir, floor_id, room_id), "exits.%s.to_spawn_id" % _text(exit, "id", ""), "Переход '%s' ведёт на несуществующий спавн '%s' входной комнаты локации '%s'" % [_text(exit, "id", ""), to_spawn_id, to_floor_ref], "Укажите spawn_id из entry_point.room_ref целевой локации"))
			else:
				errors.append(_err("bad_ref", "floors", floor_id, _room_file(base_dir, floor_id, room_id), "exits.%s" % _text(exit, "id", ""), "Переход '%s' не задаёт ни to_room_ref, ни to_floor_ref" % _text(exit, "id", ""), ""))
	# Этап 7a: пространственный хаб — config.hub_coverage (bool, по умолчанию false):
	# локация обязана представить каждую точку хаба (data/hub_locations.json) ровно
	# одной точкой с hub_location_id, и каждая такая точка должна быть достижима.
	var hub_coverage := false
	if config.has("hub_coverage") and config.get("hub_coverage") != null:
		if typeof(config.get("hub_coverage")) != TYPE_BOOL:
			errors.append(_err("bad_type", "floors", floor_id, floor_file, "config.hub_coverage", "config.hub_coverage должен быть bool", ""))
		else:
			hub_coverage = bool(config.get("hub_coverage"))
	var hub_locations := _collect_hub_locations(room_models, errors, floor_id, base_dir)
	if hub_coverage or not hub_locations.is_empty():
		_validate_hub_coverage(registry, floor_id, base_dir, floor_file, room_models, hub_locations, hub_coverage, errors, entry_room_ref, entry_spawn)
	# links.exits: ссылки на комнаты и (если задано) существующие локации
	var raw_links_exits: Variant = links.get("exits", [])
	var seen_link_exit_ids := {}
	if typeof(raw_links_exits) != TYPE_ARRAY:
		errors.append(_err("bad_type", "floors", floor_id, floor_file, "links.exits", "links.exits должен быть массивом", ""))
	else:
		for raw_link in (raw_links_exits as Array):
			if typeof(raw_link) != TYPE_DICTIONARY:
				errors.append(_err("bad_type", "floors", floor_id, floor_file, "links.exits", "Элемент links.exits должен быть объектом", ""))
				continue
			var link: Dictionary = raw_link
			var link_id := _text(link, "id", "").strip_edges()
			var link_room := _text(link, "room_ref", "").strip_edges()
			if link_id.is_empty():
				errors.append(_err("missing_field", "floors", floor_id, floor_file, "links.exits", "У выхода links.exits нет id", ""))
			elif seen_link_exit_ids.has(link_id):
				errors.append(_err("duplicate_id", "floors", floor_id, floor_file, "links.exits", "Выход links.exits '%s' указан дважды" % link_id, ""))
			seen_link_exit_ids[link_id] = true
			if link_room.is_empty() or not room_refs.has(link_room):
				errors.append(_err("unknown_ref", "floors", floor_id, floor_file, "links.exits.%s.room_ref" % link_id, "Выход '%s' ссылается на несуществующую комнату '%s'" % [link_id, link_room], ""))
			var link_to_floor := _text(link, "to_floor_ref", "").strip_edges()
			if not link_to_floor.is_empty() and (not link_to_floor.begins_with("floors/") or not registry.has("floors", _ref_id(link_to_floor))):
				errors.append(_err("unknown_ref", "floors", floor_id, floor_file, "links.exits.%s.to_floor_ref" % link_id, "Выход '%s' ссылается на несуществующую локацию '%s'" % [link_id, link_to_floor], "Для заглушки оставьте to_floor_ref: null"))
	# floor-level rewards/encounters: полная проверка файлов (схемы этапа 4).
	for raw_ref in floor_encounters:
		_load_encounter(base_dir, floor_id, String(raw_ref), encounter_models, errors, check_files)
	for raw_ref in floor_rewards:
		_load_reward(base_dir, floor_id, String(raw_ref), reward_models, errors, check_files)
	# Этап 2B: перекрёстные проверки членства ссылок (награды в floor.rewards,
	# travel_to в индексе floors, существа/варианты встреч — в индексе creatures).
	var reward_ref_set := {}
	for raw_reward_ref in floor_rewards:
		reward_ref_set[String(raw_reward_ref)] = true
	for raw_obj_id in object_models.keys():
		var obj_model: Dictionary = object_models[raw_obj_id]
		var obj_inter: Dictionary = obj_model.get("interaction", {})
		var obj_reward := String(obj_inter.get("reward_ref", "")).strip_edges()
		if not obj_reward.is_empty() and not reward_ref_set.has(obj_reward):
			if not check_files or FileAccess.file_exists(base_dir.path_join(obj_reward + ".json")):
				errors.append(_err("unknown_ref", "floors", floor_id, base_dir.path_join("floors").path_join(floor_id).path_join("objects").path_join(String(raw_obj_id) + ".json"), "interaction.grants.reward_ref", "Награда '%s' не указана в floor.rewards этажа '%s'" % [obj_reward, floor_id], "Добавьте ссылку в floor.json → rewards"))
		var obj_travel := String(obj_inter.get("travel_to", "")).strip_edges()
		if not obj_travel.is_empty() and registry != null and registry.has_method("has"):
			var travel_floor_id := _ref_id(obj_travel)
			if not travel_floor_id.is_empty() and not registry.has("floors", travel_floor_id):
				errors.append(_err("unknown_ref", "floors", floor_id, base_dir.path_join("floors").path_join(floor_id).path_join("objects").path_join(String(raw_obj_id) + ".json"), "interaction.travel_to", "Локация перехода '%s' не найдена в индексе floors" % obj_travel, "Добавьте локацию в content/floors/index.json"))
	for raw_enc_id in encounter_models.keys():
		var enc_model: Dictionary = encounter_models[raw_enc_id]
		var enc_file := base_dir.path_join("floors").path_join(floor_id).path_join("encounters").path_join(String(raw_enc_id) + ".json")
		var enc_victory: Dictionary = enc_model.get("on_victory", {}) if typeof(enc_model.get("on_victory", null)) == TYPE_DICTIONARY else {}
		var enc_reward := String(enc_victory.get("reward_ref", "")).strip_edges()
		if not enc_reward.is_empty() and not reward_ref_set.has(enc_reward):
			if not check_files or FileAccess.file_exists(base_dir.path_join(enc_reward + ".json")):
				errors.append(_err("unknown_ref", "floors", floor_id, enc_file, "on_victory.reward_ref", "Награда '%s' не указана в floor.rewards этажа '%s'" % [enc_reward, floor_id], "Добавьте ссылку в floor.json → rewards"))
		for wave_index in range((enc_model.get("waves", []) as Array).size()):
			var raw_wave: Variant = (enc_model.get("waves", []) as Array)[wave_index]
			if typeof(raw_wave) != TYPE_DICTIONARY:
				continue
			var entries: Variant = (raw_wave as Dictionary).get("entries", [])
			if typeof(entries) != TYPE_ARRAY:
				continue
			for entry_index in range((entries as Array).size()):
				var raw_entry: Variant = (entries as Array)[entry_index]
				if typeof(raw_entry) != TYPE_DICTIONARY:
					continue
				var creature_ref := String((raw_entry as Dictionary).get("creature_ref", "")).strip_edges()
				if creature_ref.is_empty() or not creature_ref.begins_with(ALLOWED_CREATURE_REF_PREFIX) or not _safe_rel(creature_ref):
					continue
				var creature_exists := not check_files or FileAccess.file_exists(base_dir.path_join(creature_ref).path_join("creature.json"))
				if creature_exists and registry != null and registry.has_method("has"):
					var creature_id := _ref_id(creature_ref)
					if not registry.has("creatures", creature_id):
						errors.append(_err("unknown_ref", "floors", floor_id, enc_file, "waves[%d].entries[%d].creature_ref" % [wave_index, entry_index], "Существо '%s' отсутствует в индексе creatures" % creature_ref, "Добавьте запись в content/creatures/index.json"))
	if not errors.is_empty():
		return {"ok": false, "errors": errors, "model": {}}
	# room_order — в порядке floor.rooms
	var room_order: Array = []
	for raw_ref in room_refs:
		room_order.append(_ref_id(String(raw_ref)))
	var model := {
		"floor_id": floor_id,
		"location_ref": "floors/%s" % floor_id,
		"name": _text(entity, "name", ""),
		"description": _text(entity, "description", ""),
		"kind": floor_kind,
		"type": floor_type,
		"floor": entity.duplicate(true),
		"tile_size": TILE_SIZE,
		"environment": env_model,
		"scene_path": scene_path,
		"difficulty": difficulty.duplicate(true),
		"links": links.duplicate(true),
		"rooms": room_models,
		"room_order": room_order,
		"room_refs": room_refs,
		"entry": {
			"room_ref": entry_room_ref,
			"room_id": _ref_id(entry_room_ref),
			"spawn_id": entry_spawn,
		},
		"objects": object_models,
		"npcs": npc_models,
		"encounters": encounter_models,
		"rewards": reward_models,
		# Этап 7a: карта точек хаба — {hub_location_id: {object_id, room_id, room_ref, position}}.
		"hub_locations": hub_locations,
	}
	return {"ok": true, "errors": [], "model": model}

## Проверяет, что spawn_id существует в entry-комнате целевой локации (для to_floor_ref).
func _cross_floor_spawn_exists(registry, base_dir: String, floor_ref: String, spawn_id: String, check_files: bool) -> bool:
	if not check_files:
		return true
	var target_floor_id := _ref_id(floor_ref)
	if target_floor_id.is_empty() or registry == null or not registry.has("floors", target_floor_id):
		return true
	var target_entity: Dictionary = registry.get_entity("floors", target_floor_id)
	if target_entity.is_empty():
		return true
	var entry: Dictionary = _dict(target_entity.get("entry_point", null))
	var room_ref := _text(entry, "room_ref", "").strip_edges()
	if room_ref.is_empty() or not _safe_rel(room_ref):
		return true
	var room_file := base_dir.path_join(room_ref + ".json")
	if not FileAccess.file_exists(room_file):
		return true
	var read := _read_json(room_file)
	if not bool(read["ok"]) or typeof(read["data"]) != TYPE_DICTIONARY:
		return true
	var raw_spawns: Variant = (read["data"] as Dictionary).get("spawns", [])
	if typeof(raw_spawns) != TYPE_ARRAY:
		return false
	for raw_spawn in (raw_spawns as Array):
		if typeof(raw_spawn) == TYPE_DICTIONARY and String((raw_spawn as Dictionary).get("id", "")).strip_edges() == spawn_id:
			return true
	return false

# --- Этап 7a: пространственный хаб (hub_location_id, покрытие, достижимость) ------------

## Собирает карту точек хаба локации: `{hub_location_id: {object_id, room_id,
## room_ref, position}}`. Дубликат hub_location_id — ошибка duplicate_hub_location.
func _collect_hub_locations(room_models: Dictionary, errors: Array, floor_id: String, base_dir: String) -> Dictionary:
	var result := {}
	var seen := {}
	for raw_room_id in room_models.keys():
		var room_id := String(raw_room_id)
		var room: Dictionary = room_models[raw_room_id]
		var room_file := base_dir.path_join("floors").path_join(floor_id).path_join("rooms").path_join(room_id + ".json")
		for raw_item in (room.get("objects", []) as Array):
			if typeof(raw_item) != TYPE_DICTIONARY:
				continue
			var item: Dictionary = raw_item
			var hub_id := String(item.get("hub_location_id", "")).strip_edges()
			if hub_id.is_empty():
				continue
			if seen.has(hub_id):
				errors.append(_err("duplicate_hub_location", "floors", floor_id, room_file, "objects", "Точка хаба '%s' представлена дважды (объекты '%s' и '%s')" % [hub_id, String(seen[hub_id]), String(item.get("id", ""))], "Каждая точка хаба — ровно один объект с hub_location_id"))
				continue
			seen[hub_id] = String(item.get("id", ""))
			result[hub_id] = {
				"object_id": String(item.get("id", "")),
				"room_id": room_id,
				"room_ref": String(room.get("ref", "")),
				"position": item.get("position", Vector2.ZERO),
			}
	return result

## Контент точек хаба для проверки покрытия: из ContentRegistry (legacy-вид `hub`,
## загрузчик HubLoader → data/hub_locations.json; тесты могут подменить данные
## через `set_legacy_data("hub", ...)`).
func _hub_content_for_validation(registry) -> Dictionary:
	if registry != null and registry.has_method("legacy_data"):
		var legacy: Variant = registry.legacy_data("hub")
		if typeof(legacy) == TYPE_DICTIONARY:
			return legacy as Dictionary
	return {}

## Проверяет покрытие точек хаба (при config.hub_coverage) и достижимость каждой
## точки/переходов (BFS по тайлам с коллайдером игрока 12×10). При
## `require_full = false` (локация без config.hub_coverage, но с hub_location_id)
## выполняется только проверка неизвестных id — полная достижимость отключена.
func _validate_hub_coverage(registry, floor_id: String, base_dir: String, floor_file: String, room_models: Dictionary, hub_locations: Dictionary, require_full: bool, errors: Array, entry_room_ref: String, entry_spawn_id: String) -> void:
	var hub_entity := _hub_content_for_validation(registry)
	var known: Dictionary = {}
	if not hub_entity.is_empty():
		var raw_locations: Variant = hub_entity.get("locations", [])
		if typeof(raw_locations) == TYPE_ARRAY:
			for raw_loc in (raw_locations as Array):
				if typeof(raw_loc) != TYPE_DICTIONARY:
					continue
				var loc_id := String((raw_loc as Dictionary).get("id", "")).strip_edges()
				if not loc_id.is_empty():
					known[loc_id] = true
	if not known.is_empty():
		for raw_hub_id in hub_locations.keys():
			var hub_id := String(raw_hub_id)
			if known.has(hub_id):
				continue
			var info: Dictionary = hub_locations[raw_hub_id]
			var room_file := base_dir.path_join("floors").path_join(floor_id).path_join("rooms").path_join(String(info.get("room_id", "")) + ".json")
			errors.append(_err("unknown_ref", "floors", floor_id, room_file, "hub_location_id", "Точка хаба '%s' отсутствует в data/hub_locations.json" % hub_id, "Используйте id из data/hub_locations.json"))
	if not require_full:
		return
	if known.is_empty():
		errors.append(_err("hub_unavailable", "floors", floor_id, floor_file, "config.hub_coverage", "Не удалось загрузить точки хаба (data/hub_locations.json) для проверки покрытия", "Проверьте data/hub_locations.json / legacy-вид hub"))
	else:
		for raw_loc_id in known.keys():
			var loc_id := String(raw_loc_id)
			if hub_locations.has(loc_id):
				continue
			errors.append(_err("hub_location_missing", "floors", floor_id, floor_file, "config.hub_coverage", "Точка хаба '%s' не представлена объектом с hub_location_id" % loc_id, "Добавьте объект с hub_location_id = '%s' в одну из комнат" % loc_id))
	_validate_hub_reachability(floor_id, base_dir, room_models, hub_locations, entry_room_ref, entry_spawn_id, errors)

## BFS-проверка достижимости хаба: BFS стартует от фактических точек прибытия
## (entry_point для комнаты входа и to_spawn_id переходов из уже достижимых
## комнат), а не от всех спавнов; проверяются достижимость зон всех переходов
## без требований (включая to_floor_ref) и подход к каждой точке хаба (радиус
## взаимодействия 40 px с учётом позиции игрока внутри свободных тайлов).
func _validate_hub_reachability(floor_id: String, base_dir: String, room_models: Dictionary, hub_locations: Dictionary, entry_room_ref: String, entry_spawn_id: String, errors: Array) -> void:
	var entry_room_id := _ref_id(entry_room_ref)
	if entry_room_id.is_empty() or not room_models.has(entry_room_id):
		return
	var entry_room: Dictionary = room_models[entry_room_id]
	var entry_spawns: Dictionary = entry_room.get("spawns", {})
	var entry_spawn := entry_spawn_id.strip_edges()
	if not entry_spawns.has(entry_spawn):
		if entry_spawns.is_empty():
			return
		var spawn_keys: Array = entry_spawns.keys()
		spawn_keys.sort()
		entry_spawn = String(spawn_keys[0])
	# seeds[room_id] = {spawn_id: true} — точки прибытия, из которых BFS строит достижимость.
	var seeds := {entry_room_id: {entry_spawn: true}}
	var cell_cache := {}
	var exit_errors := {}
	var queue: Array = [entry_room_id]
	while not queue.is_empty():
		var rid := String(queue.pop_front())
		if not room_models.has(rid):
			continue
		var seed_ids: Dictionary = seeds.get(rid, {})
		var room: Dictionary = room_models[rid]
		var cells: Dictionary = _reachable_cells_for_room(room, seed_ids)
		cell_cache[rid] = cells
		var room_file := base_dir.path_join("floors").path_join(floor_id).path_join("rooms").path_join(rid + ".json")
		for raw_exit in (room.get("exits", []) as Array):
			if typeof(raw_exit) != TYPE_DICTIONARY:
				continue
			var exit: Dictionary = raw_exit
			if not (exit.get("requires_flags", []) as Array).is_empty():
				continue
			var exit_id := String(exit.get("id", ""))
			var exit_key := "%s|%s" % [rid, exit_id]
			var exit_rect: Rect2 = exit.get("rect", Rect2())
			var exit_reachable := _hub_area_reachable(cells, room, exit_rect)
			if not exit_reachable:
				if not exit_errors.has(exit_key):
					exit_errors[exit_key] = true
					errors.append(_err("exit_unreachable", "floors", floor_id, room_file, "exits.%s" % exit_id, "Переход '%s' недостижим из фактических точек прибытия комнаты '%s'" % [exit_id, rid], "Освободите проход к зоне перехода"))
				continue
			var target := String(exit.get("to_room_id", "")).strip_edges()
			if target.is_empty() or not room_models.has(target):
				# to_floor_ref: зона перехода проверена, целевая локация валидируется своей моделью.
				continue
			var to_spawn := String(exit.get("to_spawn_id", ""))
			if not (room_models[target].get("spawns", {}) as Dictionary).has(to_spawn):
				continue
			if not seeds.has(target):
				seeds[target] = {}
			if not (seeds[target] as Dictionary).has(to_spawn):
				(seeds[target] as Dictionary)[to_spawn] = true
				queue.append(target)
	for raw_hub_id in hub_locations.keys():
		var hub_id := String(raw_hub_id)
		var info: Dictionary = hub_locations[raw_hub_id]
		var rid := String(info.get("room_id", ""))
		var object_pos: Vector2 = info.get("position", Vector2.ZERO) as Vector2
		var reachable := false
		if cell_cache.has(rid):
			reachable = _hub_object_reachable(cell_cache[rid] as Dictionary, room_models[rid], object_pos)
		if reachable:
			continue
		var room_file := base_dir.path_join("floors").path_join(floor_id).path_join("rooms").path_join(rid + ".json")
		errors.append(_err("hub_location_unreachable", "floors", floor_id, room_file, "objects", "Точка хаба '%s' (%s) недостижима для взаимодействия" % [hub_id, String(info.get("object_id", ""))], "Оставьте свободный подход в радиусе 40 px от объекта"))

## Позиция ног в клетке: тайл-центр со сдвигом вниз, чтобы коллайдер 12×10
## целиком помещался в один тайл (в т.ч. в верхнем ряду y=0).
func _hub_cell_foot(cell: Vector2i) -> Vector2:
	return Vector2(float(cell.x * TILE_SIZE) + TILE_SIZE * 0.5, float(cell.y * TILE_SIZE) + TILE_SIZE * 0.5 + 4.0)

func _hub_player_rect_at(foot: Vector2) -> Rect2:
	return Rect2(foot.x - PLAYER_HALF_WIDTH, foot.y - PLAYER_COLLIDER_HEIGHT, PLAYER_HALF_WIDTH * 2.0, PLAYER_COLLIDER_HEIGHT)

func _hub_cell_player_rect(cell: Vector2i) -> Rect2:
	return _hub_player_rect_at(_hub_cell_foot(cell))

func _hub_position_walkable(foot: Vector2, solids: Array, bounds: Rect2) -> bool:
	var rect := _hub_player_rect_at(foot)
	if not bounds.encloses(rect):
		return false
	for raw_solid in solids:
		if rect.intersects(raw_solid as Rect2):
			return false
	return true

func _hub_cell_walkable(cell: Vector2i, solids: Array, bounds: Rect2) -> bool:
	return _hub_position_walkable(_hub_cell_foot(cell), solids, bounds)

## Достижима ли зона (прямоугольник) из набора достижимых клеток: игрок может
## стоять в клетке или сместиться в её пределах на ±4 px (пока позиция свободна).
func _hub_area_reachable(cells: Dictionary, room: Dictionary, area: Rect2) -> bool:
	var solids: Array = room.get("solids", [])
	var bounds: Rect2 = room.get("bounds_px", Rect2())
	for raw_cell in cells.keys():
		var cell: Vector2i = raw_cell
		var foot := _hub_cell_foot(cell)
		for offset in [Vector2.ZERO, Vector2(4.0, 0.0), Vector2(-4.0, 0.0), Vector2(0.0, 4.0), Vector2(0.0, -4.0)]:
			var pos: Vector2 = foot + offset
			if not _hub_position_walkable(pos, solids, bounds):
				continue
			if _hub_player_rect_at(pos).intersects(area):
				return true
	return false

## Достижим ли объект для взаимодействия (расстояние ног до объекта ≤ 40 px).
func _hub_object_reachable(cells: Dictionary, room: Dictionary, object_pos: Vector2) -> bool:
	var solids: Array = room.get("solids", [])
	var bounds: Rect2 = room.get("bounds_px", Rect2())
	for raw_cell in cells.keys():
		var cell: Vector2i = raw_cell
		var foot := _hub_cell_foot(cell)
		for offset in [Vector2.ZERO, Vector2(4.0, 0.0), Vector2(-4.0, 0.0), Vector2(0.0, 4.0), Vector2(0.0, -4.0)]:
			var pos: Vector2 = foot + offset
			if not _hub_position_walkable(pos, solids, bounds):
				continue
			if pos.distance_to(object_pos) <= HUB_INTERACT_RANGE_PX + 0.001:
				return true
	return false

## Множество клеток комнаты, достижимых из указанных точек прибытия (seed_ids:
## {spawn_id: true}; BFS по 4 соседям).
func _reachable_cells_for_room(room: Dictionary, seed_ids: Dictionary) -> Dictionary:
	var result := {}
	var size: Dictionary = room.get("size", {})
	var width := int(size.get("w", 0))
	var height := int(size.get("h", 0))
	if width <= 0 or height <= 0 or seed_ids.is_empty():
		return result
	var solids: Array = room.get("solids", [])
	var bounds: Rect2 = room.get("bounds_px", Rect2())
	var walkable := {}
	for ty in range(height):
		for tx in range(width):
			var cell := Vector2i(tx, ty)
			if _hub_cell_walkable(cell, solids, bounds):
				walkable[cell] = true
	var queue: Array = []
	var spawns: Variant = room.get("spawns", {})
	if typeof(spawns) == TYPE_DICTIONARY:
		for raw_spawn_id in seed_ids.keys():
			var spawn_value: Variant = (spawns as Dictionary).get(String(raw_spawn_id), null)
			if typeof(spawn_value) != TYPE_VECTOR2:
				continue
			var spawn_pos: Vector2 = spawn_value
			var cx := int(floor(spawn_pos.x / float(TILE_SIZE)))
			var cy := int(floor(spawn_pos.y / float(TILE_SIZE)))
			# Клетки вокруг спавна, достижимые из фактической позиции спавна
			# (радиус 1 тайл; если у стены клеток нет — расширяем до 2 тайлов).
			var seeded_here := 0
			for radius in [1, 2]:
				for oy in range(-radius, radius + 1):
					for ox in range(-radius, radius + 1):
						var cell := Vector2i(cx + ox, cy + oy)
						if not walkable.has(cell) or result.has(cell):
							continue
						var foot := _hub_cell_foot(cell)
						if foot.distance_to(spawn_pos) <= float(TILE_SIZE) * (1.5 if radius == 1 else 2.5) + 0.001 and _hub_visible_between(spawn_pos, foot, solids, bounds):
							result[cell] = true
							queue.append(cell)
							seeded_here += 1
				if seeded_here > 0:
					break
	var offsets := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	while not queue.is_empty():
		var current: Vector2i = queue.pop_front()
		for offset in offsets:
			var next: Vector2i = current + offset
			if result.has(next) or not walkable.has(next):
				continue
			result[next] = true
			queue.append(next)
	return result

## Свободен ли прямой отрезок между позициями ног (проверка 5 точек; для засева
## клеток у спавна, чтобы не «перепрыгнуть» стену между спавном и клеткой).
func _hub_visible_between(from_pos: Vector2, to_pos: Vector2, solids: Array, bounds: Rect2) -> bool:
	for step in range(5):
		var t := float(step) / 4.0
		var pos := from_pos.lerp(to_pos, t)
		if not _hub_position_walkable(pos, solids, bounds):
			return false
	return true

func _creature_has_variant(base_dir: String, creature_ref: String, variant_id: String) -> bool:
	var creature_read := _read_json(base_dir.path_join(creature_ref).path_join("creature.json"))
	if not bool(creature_read["ok"]) or typeof(creature_read["data"]) != TYPE_DICTIONARY:
		return false
	var raw_variants: Variant = (creature_read["data"] as Dictionary).get("variants", [])
	if typeof(raw_variants) != TYPE_ARRAY:
		return false
	for raw_variant in (raw_variants as Array):
		if typeof(raw_variant) == TYPE_DICTIONARY and String((raw_variant as Dictionary).get("id", "")) == variant_id:
			return true
	return false

func _validate_difficulty(floor_id: String, floor_file: String, difficulty: Dictionary, errors: Array) -> void:
	if difficulty.has("tier"):
		if not _is_number_value(difficulty.get("tier")):
			errors.append(_err("bad_type", "floors", floor_id, floor_file, "difficulty.tier", "tier должен быть числом", ""))
		elif _num(difficulty.get("tier"), -1.0) < 0.0 or _num(difficulty.get("tier"), -1.0) > 9.0:
			errors.append(_err("bad_value", "floors", floor_id, floor_file, "difficulty.tier", "tier должен быть в диапазоне 0..9", ""))
	if difficulty.has("level_hint"):
		var hint: Variant = difficulty.get("level_hint")
		if typeof(hint) != TYPE_ARRAY or (hint as Array).size() != 2:
			errors.append(_err("bad_value", "floors", floor_id, floor_file, "difficulty.level_hint", "level_hint должен быть массивом из двух чисел [min, max]", ""))
		else:
			for i in range(2):
				var value: Variant = (hint as Array)[i]
				if not _is_number_value(value) or _num(value, 0.0) < 1.0 or _num(value, 0.0) > 99.0:
					errors.append(_err("bad_value", "floors", floor_id, floor_file, "difficulty.level_hint[%d]" % i, "Уровень в level_hint должен быть числом 1..99", ""))
			if (hint as Array).size() == 2 and typeof((hint as Array)[0]) in [TYPE_INT, TYPE_FLOAT] and typeof((hint as Array)[1]) in [TYPE_INT, TYPE_FLOAT] and _num((hint as Array)[0], 0.0) > _num((hint as Array)[1], 0.0):
				errors.append(_err("bad_value", "floors", floor_id, floor_file, "difficulty.level_hint", "level_hint[0] не может быть больше level_hint[1]", ""))
	for size_key in ["party_size_min", "party_size_max"]:
		if difficulty.has(size_key):
			if not _is_number_value(difficulty.get(size_key)):
				errors.append(_err("bad_type", "floors", floor_id, floor_file, "difficulty.%s" % size_key, "%s должен быть числом" % size_key, ""))
			elif _num(difficulty.get(size_key), 0.0) < 1.0 or _num(difficulty.get(size_key), 0.0) > 5.0:
				errors.append(_err("bad_value", "floors", floor_id, floor_file, "difficulty.%s" % size_key, "%s должен быть в диапазоне 1..5" % size_key, ""))
	for raw_key in difficulty.keys():
		if not ["tier", "level_hint", "party_size_min", "party_size_max"].has(String(raw_key)):
			errors.append(_err("unsupported_field", "floors", floor_id, floor_file, "difficulty.%s" % String(raw_key), "Неподдерживаемое поле difficulty.%s" % String(raw_key), ""))

func _validate_map(registry, floor_id: String, floor_file: String, map_file: String, map_data: Dictionary, env_ref: String, errors: Array) -> void:
	_check_schema(map_data, "floors", floor_id, map_file, errors)
	if _text(map_data, "floor_id", "").strip_edges() != floor_id:
		errors.append(_err("bad_id", "floors", floor_id, map_file, "floor_id", "map.floor_id '%s' не совпадает с '%s'" % [_text(map_data, "floor_id", ""), floor_id], ""))
	if int(_num(map_data.get("tile_size", 0), 0.0)) != TILE_SIZE:
		errors.append(_err("bad_value", "floors", floor_id, map_file, "tile_size", "map.tile_size должен быть %d" % TILE_SIZE, ""))
	var tileset_ref := _text(map_data, "tileset_ref", "").strip_edges()
	if not env_ref.is_empty() and tileset_ref != env_ref:
		errors.append(_err("bad_ref", "floors", floor_id, map_file, "tileset_ref", "map.tileset_ref '%s' не совпадает с config.environment_ref '%s'" % [tileset_ref, env_ref], ""))
	var raw_rooms: Variant = map_data.get("rooms", null)
	if typeof(raw_rooms) != TYPE_ARRAY or (raw_rooms as Array).is_empty():
		errors.append(_err("missing_field", "floors", floor_id, map_file, "rooms", "map.rooms должен быть непустым массивом ссылок на комнаты", ""))

func _validate_map_consistency(floor_id: String, map_file: String, map_data: Dictionary, room_refs: Array, entry_room_ref: String, entry_spawn: String, errors: Array) -> void:
	var raw_map_rooms: Variant = map_data.get("rooms", [])
	if typeof(raw_map_rooms) == TYPE_ARRAY:
		var map_rooms: Array = raw_map_rooms
		for raw_ref in room_refs:
			if not map_rooms.has(String(raw_ref)):
				errors.append(_err("unknown_ref", "floors", floor_id, map_file, "rooms", "Комната '%s' отсутствует в map.rooms" % String(raw_ref), "Синхронизируйте map/map.json с floor.rooms"))
		for raw_ref in map_rooms:
			if typeof(raw_ref) != TYPE_STRING or not room_refs.has(raw_ref):
				errors.append(_err("unknown_ref", "floors", floor_id, map_file, "rooms", "map.rooms ссылается на комнату вне floor.rooms: '%s'" % str(raw_ref), "Синхронизируйте map/map.json с floor.rooms"))
	if map_data.has("entry"):
		if typeof(map_data.get("entry")) != TYPE_DICTIONARY:
			errors.append(_err("bad_type", "floors", floor_id, map_file, "entry", "map.entry должен быть объектом", ""))
		else:
			var map_entry: Dictionary = map_data.get("entry") as Dictionary
			if _text(map_entry, "room_ref", "").strip_edges() != entry_room_ref or _text(map_entry, "spawn_id", "").strip_edges() != entry_spawn:
				errors.append(_err("bad_ref", "floors", floor_id, map_file, "entry", "map.entry не совпадает с floor.entry_point", "Синхронизируйте точку входа"))

# --- Окружение --------------------------------------------------------------------

func _build_environment(registry, env_id: String, entity: Dictionary, check_files: bool) -> Dictionary:
	var errors: Array = []
	var base_dir := String(registry.base_dir).trim_suffix("/") if registry != null else "res://content"
	var env_file := base_dir.path_join("environments").path_join(env_id + ".json")
	_check_schema(entity, "environments", env_id, env_file, errors)
	if _text(entity, "id", "").strip_edges() != env_id:
		errors.append(_err("bad_id", "environments", env_id, env_file, "id", "id окружения '%s' не совпадает с '%s'" % [_text(entity, "id", ""), env_id], ""))
	var env_kind := _text(entity, "kind", "").strip_edges()
	if env_kind.is_empty():
		errors.append(_err("missing_field", "environments", env_id, env_file, "kind", "Не указан kind окружения", ""))
	if int(_num(entity.get("tile_size", 0), 0.0)) != TILE_SIZE:
		errors.append(_err("bad_value", "environments", env_id, env_file, "tile_size", "tile_size окружения должен быть %d" % TILE_SIZE, ""))
	var tileset := _dict(entity.get("tileset", null))
	var sheet_rel := _text(tileset, "sheet", "").strip_edges()
	var columns := int(_num(tileset.get("columns", 0), 0.0))
	var rows := int(_num(tileset.get("rows", 0), 0.0))
	var sheet_path := ""
	var sheet_size := Vector2i.ZERO
	if sheet_rel.is_empty() or not _safe_rel(sheet_rel):
		errors.append(_err("missing_field", "environments", env_id, env_file, "tileset.sheet", "Не указан tileset.sheet (относительный путь от content/)", ""))
	elif columns <= 0 or rows <= 0 or columns > 64 or rows > 64:
		errors.append(_err("bad_value", "environments", env_id, env_file, "tileset.columns", "tileset.columns/rows должны быть в диапазоне 1..64", ""))
	else:
		sheet_path = base_dir.path_join(sheet_rel)
		if check_files:
			if not FileAccess.file_exists(sheet_path):
				errors.append(_err("file_not_found", "environments", env_id, sheet_path, "tileset.sheet", "PNG тайлсета не найден: %s" % sheet_rel, "Запустите tools/build_world_assets.gd"))
			else:
				sheet_size = _png_size(sheet_path, errors, "environments", env_id, sheet_path)
				if sheet_size != Vector2i.ZERO and sheet_size != Vector2i(columns * TILE_SIZE, rows * TILE_SIZE):
					errors.append(_err("bad_value", "environments", env_id, sheet_path, "tileset.sheet", "Размер тайлсета %dx%d не равен %dx%d (columns*16 x rows*16)" % [sheet_size.x, sheet_size.y, columns * TILE_SIZE, rows * TILE_SIZE], ""))
	var tiles := {}
	var raw_tiles: Variant = tileset.get("tiles", null)
	if typeof(raw_tiles) != TYPE_DICTIONARY or (raw_tiles as Dictionary).is_empty():
		errors.append(_err("missing_field", "environments", env_id, env_file, "tileset.tiles", "Список тайлов tileset.tiles пуст", ""))
	else:
		for raw_key in (raw_tiles as Dictionary).keys():
			var tile_id := String(raw_key)
			if not _is_slug(tile_id):
				errors.append(_err("bad_id", "environments", env_id, env_file, "tileset.tiles.%s" % tile_id, "Некорректный id тайла '%s'" % tile_id, ""))
				continue
			var cell := _dict((raw_tiles as Dictionary)[raw_key])
			var col := int(_num(cell.get("col", -1), -1.0))
			var row := int(_num(cell.get("row", -1), -1.0))
			if col < 0 or row < 0 or col >= columns or row >= rows:
				errors.append(_err("out_of_bounds", "environments", env_id, env_file, "tileset.tiles.%s" % tile_id, "Тайл '%s' (%d,%d) вне сетки тайлсета %dx%d" % [tile_id, col, row, columns, rows], ""))
				continue
			tiles[tile_id] = Vector2i(col, row)
	var sprites := {}
	var raw_sprites: Variant = entity.get("sprites", {})
	if typeof(raw_sprites) != TYPE_DICTIONARY:
		errors.append(_err("bad_type", "environments", env_id, env_file, "sprites", "sprites должен быть объектом {sprite_key: путь}", ""))
	else:
		for raw_key in (raw_sprites as Dictionary).keys():
			var sprite_key := String(raw_key)
			var sprite_rel := String((raw_sprites as Dictionary)[raw_key]).strip_edges()
			if not _is_slug(sprite_key):
				errors.append(_err("bad_id", "environments", env_id, env_file, "sprites.%s" % sprite_key, "Некорректный sprite_key '%s'" % sprite_key, ""))
				continue
			if not _safe_rel(sprite_rel):
				errors.append(_err("bad_ref", "environments", env_id, env_file, "sprites.%s" % sprite_key, "Некорректный путь спрайта '%s'" % sprite_rel, ""))
				continue
			var sprite_path := base_dir.path_join(sprite_rel)
			if check_files:
				if not FileAccess.file_exists(sprite_path):
					errors.append(_err("file_not_found", "environments", env_id, sprite_path, "sprites.%s" % sprite_key, "PNG спрайта не найден: %s" % sprite_rel, "Запустите tools/build_world_assets.gd"))
				else:
					var sprite_size := _png_size(sprite_path, errors, "environments", env_id, sprite_path)
					if sprite_size != Vector2i.ZERO and (sprite_size.x < 8 or sprite_size.y < 8 or sprite_size.x > 256 or sprite_size.y > 256 or sprite_size.x % 8 != 0 or sprite_size.y % 8 != 0):
						errors.append(_err("bad_value", "environments", env_id, sprite_path, "sprites.%s" % sprite_key, "Размер спрайта %dx%d должен быть в диапазоне 8..256 и кратен 8 px" % [sprite_size.x, sprite_size.y], ""))
			sprites[sprite_key] = sprite_path
	var palette: Array = []
	var raw_palette: Variant = entity.get("palette", [])
	if typeof(raw_palette) != TYPE_ARRAY:
		errors.append(_err("bad_type", "environments", env_id, env_file, "palette", "palette должен быть массивом hex-цветов", ""))
	else:
		for raw_color in (raw_palette as Array):
			var color_text := String(raw_color).strip_edges()
			if not _is_hex_color(color_text):
				errors.append(_err("bad_value", "environments", env_id, env_file, "palette", "Некорректный цвет палитры '%s'" % color_text, "Формат: #rrggbb"))
			else:
				palette.append(color_text)
	var model := {
		"id": env_id,
		"ref": "environments/%s" % env_id,
		"kind": env_kind,
		"name": _text(entity, "name", ""),
		"description": _text(entity, "description", ""),
		"tile_size": TILE_SIZE,
		"columns": columns,
		"rows": rows,
		"sheet_path": sheet_path,
		"sheet_size": sheet_size,
		"tiles": tiles,
		"sprites": sprites,
		"palette": palette,
		"collision_hints": _string_array(entity.get("collision_hints", [])),
	}
	return {"ok": errors.is_empty(), "errors": errors, "model": model if errors.is_empty() else {}}

# --- Комната ----------------------------------------------------------------------

func _validate_and_build_room(registry, base_dir: String, floor_id: String, room_id: String, room_ref: String, room_file: String, room_raw: Dictionary, env_model: Dictionary, env_tiles: Dictionary, object_models: Dictionary, npc_models: Dictionary, encounter_models: Dictionary, valid_room_refs: Array, check_files: bool, errors: Array) -> Dictionary:
	_check_schema(room_raw, "floors", floor_id, room_file, errors)
	if _text(room_raw, "id", "").strip_edges() != room_id:
		errors.append(_err("bad_id", "floors", floor_id, room_file, "id", "id комнаты '%s' не совпадает с '%s'" % [_text(room_raw, "id", ""), room_id], ""))
	if _text(room_raw, "floor_id", "").strip_edges() != floor_id:
		errors.append(_err("bad_id", "floors", floor_id, room_file, "floor_id", "floor_id комнаты '%s' не совпадает с '%s'" % [_text(room_raw, "floor_id", ""), floor_id], ""))
	_require_text(room_raw, "title", "floors", floor_id, room_file, errors)
	var room_kind := _text(room_raw, "kind", "").strip_edges()
	if not ALLOWED_ROOM_KINDS.has(room_kind):
		errors.append(_err("bad_type", "floors", floor_id, room_file, "kind", "Недопустимый kind комнаты '%s'" % room_kind, ""))
	var size := _dict(room_raw.get("size", null))
	var width_tiles := int(_num(size.get("w", 0), 0.0))
	var height_tiles := int(_num(size.get("h", 0), 0.0))
	if width_tiles <= 0 or height_tiles <= 0 or width_tiles > MAX_ROOM_TILES or height_tiles > MAX_ROOM_TILES:
		errors.append(_err("bad_value", "floors", floor_id, room_file, "size", "size комнаты должен быть в диапазоне 1..%d тайлов (получено %dx%d)" % [MAX_ROOM_TILES, width_tiles, height_tiles], ""))
		return {}
	var bounds_px := Rect2(0.0, 0.0, float(width_tiles * TILE_SIZE), float(height_tiles * TILE_SIZE))
	# Слои
	var layers_raw := {}
	if not room_raw.has("layers") or typeof(room_raw.get("layers")) != TYPE_DICTIONARY:
		errors.append(_err("missing_field", "floors", floor_id, room_file, "layers", "layers должен быть объектом {ground, decor}", ""))
	elif typeof(room_raw.get("layers")) == TYPE_DICTIONARY:
		layers_raw = room_raw.get("layers") as Dictionary
	var ground_raw := {}
	if layers_raw.has("ground") and typeof(layers_raw.get("ground")) == TYPE_DICTIONARY:
		ground_raw = layers_raw.get("ground") as Dictionary
	elif layers_raw.has("ground"):
		errors.append(_err("bad_type", "floors", floor_id, room_file, "layers.ground", "layers.ground должен быть объектом", ""))
	var ground_fill := _text(ground_raw, "fill", "").strip_edges()
	if ground_fill.is_empty():
		errors.append(_err("missing_field", "floors", floor_id, room_file, "layers.ground.fill", "Не указан базовый тайл layers.ground.fill", ""))
	elif not env_tiles.is_empty() and not env_tiles.has(ground_fill):
		errors.append(_err("unknown_tile", "floors", floor_id, room_file, "layers.ground.fill", "Тайл '%s' отсутствует в окружении" % ground_fill, "Добавьте тайл в tileset.tiles окружения"))
	var ground_patches: Array = []
	var raw_patches: Variant = ground_raw.get("patches", [])
	if typeof(raw_patches) != TYPE_ARRAY:
		errors.append(_err("bad_type", "floors", floor_id, room_file, "layers.ground.patches", "patches должен быть массивом", ""))
	else:
		for index in range((raw_patches as Array).size()):
			var patch_raw: Variant = (raw_patches as Array)[index]
			var field := "layers.ground.patches[%d]" % index
			var parsed := _parse_tile_rect(patch_raw, field, floor_id, room_file, width_tiles, height_tiles, env_tiles, errors)
			if not parsed.is_empty():
				ground_patches.append(parsed)
	var decor_tiles: Array = []
	var decor_raw := {}
	if layers_raw.has("decor"):
		if typeof(layers_raw.get("decor")) != TYPE_DICTIONARY:
			errors.append(_err("bad_type", "floors", floor_id, room_file, "layers.decor", "layers.decor должен быть объектом", ""))
		else:
			decor_raw = layers_raw.get("decor") as Dictionary
	var raw_decor_tiles: Variant = decor_raw.get("tiles", [])
	if typeof(raw_decor_tiles) != TYPE_ARRAY:
		errors.append(_err("bad_type", "floors", floor_id, room_file, "layers.decor.tiles", "decor.tiles должен быть массивом", ""))
	else:
		for index in range((raw_decor_tiles as Array).size()):
			var decor_raw_item: Variant = (raw_decor_tiles as Array)[index]
			var field := "layers.decor.tiles[%d]" % index
			var parsed := _parse_tile_rect(decor_raw_item, field, floor_id, room_file, width_tiles, height_tiles, env_tiles, errors)
			if not parsed.is_empty():
				decor_tiles.append(parsed)
	# Коллизии (прямоугольники в тайлах)
	var solids: Array = []
	var raw_solids: Variant = room_raw.get("collisions", [])
	if typeof(raw_solids) != TYPE_ARRAY:
		errors.append(_err("bad_type", "floors", floor_id, room_file, "collisions", "collisions должен быть массивом прямоугольников", ""))
	else:
		for index in range((raw_solids as Array).size()):
			var solid_raw: Variant = (raw_solids as Array)[index]
			var field := "collisions[%d]" % index
			if typeof(solid_raw) != TYPE_DICTIONARY:
				errors.append(_err("bad_type", "floors", floor_id, room_file, field, "Коллизия должна быть объектом {x, y, w, h} в тайлах", ""))
				continue
			var solid_dict: Dictionary = solid_raw
			if not (_has_number(solid_dict, "x") and _has_number(solid_dict, "y") and _has_number(solid_dict, "w") and _has_number(solid_dict, "h")):
				errors.append(_err("bad_type", "floors", floor_id, room_file, field, "Коллизия должна задавать числовые x, y, w, h в тайлах", ""))
				continue
			var sx := int(_num(solid_dict.get("x", 0), 0.0))
			var sy := int(_num(solid_dict.get("y", 0), 0.0))
			var sw := int(_num(solid_dict.get("w", 0), 0.0))
			var sh := int(_num(solid_dict.get("h", 0), 0.0))
			if sw <= 0 or sh <= 0:
				errors.append(_err("bad_value", "floors", floor_id, room_file, field, "Коллизия должна иметь w>0 и h>0", ""))
				continue
			if sx < 0 or sy < 0 or sx + sw > width_tiles or sy + sh > height_tiles:
				errors.append(_err("out_of_bounds", "floors", floor_id, room_file, field, "Коллизия (%d,%d,%d,%d) выходит за размеры комнаты %dx%d" % [sx, sy, sw, sh, width_tiles, height_tiles], ""))
				continue
			solids.append(Rect2(float(sx * TILE_SIZE), float(sy * TILE_SIZE), float(sw * TILE_SIZE), float(sh * TILE_SIZE)))
	# Спавны
	var spawns := {}
	var raw_spawns: Variant = room_raw.get("spawns", null)
	if typeof(raw_spawns) != TYPE_ARRAY or (raw_spawns as Array).is_empty():
		errors.append(_err("missing_field", "floors", floor_id, room_file, "spawns", "В комнате нет точек спавна", "Добавьте хотя бы один spawn (id, x, y)"))
	else:
		for index in range((raw_spawns as Array).size()):
			var spawn_raw: Variant = (raw_spawns as Array)[index]
			if typeof(spawn_raw) != TYPE_DICTIONARY:
				errors.append(_err("bad_type", "floors", floor_id, room_file, "spawns[%d]" % index, "Спавн должен быть объектом", ""))
				continue
			var spawn: Dictionary = spawn_raw
			var spawn_id := _text(spawn, "id", "").strip_edges()
			if not _is_slug(spawn_id):
				errors.append(_err("bad_id", "floors", floor_id, room_file, "spawns[%d].id" % index, "Некорректный id спавна '%s'" % spawn_id, ""))
				continue
			if spawns.has(spawn_id):
				errors.append(_err("duplicate_id", "floors", floor_id, room_file, "spawns[%d].id" % index, "Дублирующийся id спавна '%s'" % spawn_id, ""))
				continue
			var point: Variant = _parse_point(spawn, bounds_px, "spawns[%d]" % index, floor_id, room_file, errors)
			if point == null:
				continue
			# Спавн обязан быть в проходимой зоне (не пересекает коллизии и границы).
			# Тот же коллайдер, что у домена ExplorationService: Rect2(x-6, y-10, 12, 10) (anchor ног — низ-центр).
			var spawn_rect := Rect2((point as Vector2).x - PLAYER_HALF_WIDTH, (point as Vector2).y - PLAYER_COLLIDER_HEIGHT, PLAYER_HALF_WIDTH * 2.0, PLAYER_COLLIDER_HEIGHT)
			if not bounds_px.encloses(spawn_rect):
				errors.append(_err("out_of_bounds", "floors", floor_id, room_file, "spawns[%d]" % index, "Спавн '%s' выходит за границы комнаты с учётом коллайдера" % spawn_id, ""))
			for solid in solids:
				if spawn_rect.intersects(solid as Rect2):
					errors.append(_err("spawn_blocked", "floors", floor_id, room_file, "spawns[%d]" % index, "Спавн '%s' находится в непроходимой зоне (пересекает коллизию)" % spawn_id, "Перенесите спавн на свободный тайл"))
					break
			spawns[spawn_id] = point
	# Объекты комнаты
	var room_objects: Array = []
	for item in _validate_room_placements(base_dir, floor_id, room_id, room_file, room_raw, "objects", "floors/%s/objects/" % floor_id, object_models, env_model, bounds_px, encounter_models, valid_room_refs, check_files, errors):
		room_objects.append(item)
	# NPC комнаты
	var room_npcs: Array = []
	for item in _validate_room_placements(base_dir, floor_id, room_id, room_file, room_raw, "npcs", "floors/%s/npcs/" % floor_id, npc_models, env_model, bounds_px, encounter_models, valid_room_refs, check_files, errors):
		room_npcs.append(item)
	# Триггеры комнаты
	var triggers: Array = []
	var seen_trigger_ids := {}
	var raw_triggers: Variant = room_raw.get("triggers", [])
	if typeof(raw_triggers) != TYPE_ARRAY:
		errors.append(_err("bad_type", "floors", floor_id, room_file, "triggers", "triggers должен быть массивом", ""))
	else:
		for index in range((raw_triggers as Array).size()):
			var trigger_raw: Variant = (raw_triggers as Array)[index]
			if typeof(trigger_raw) != TYPE_DICTIONARY:
				errors.append(_err("bad_type", "floors", floor_id, room_file, "triggers[%d]" % index, "Триггер должен быть объектом", ""))
				continue
			var trigger: Dictionary = trigger_raw
			var trigger_id := _text(trigger, "id", "").strip_edges()
			if not _is_slug(trigger_id):
				errors.append(_err("bad_id", "floors", floor_id, room_file, "triggers[%d].id" % index, "Некорректный id триггера '%s'" % trigger_id, ""))
				continue
			if seen_trigger_ids.has(trigger_id):
				errors.append(_err("duplicate_id", "floors", floor_id, room_file, "triggers[%d].id" % index, "Дублирующийся id триггера '%s'" % trigger_id, ""))
				continue
			seen_trigger_ids[trigger_id] = true
			var trigger_kind := _text(trigger, "kind", "").strip_edges()
			if not ALLOWED_TRIGGER_KINDS.has(trigger_kind):
				errors.append(_err("bad_type", "floors", floor_id, room_file, "triggers[%d].kind" % index, "Недопустимый kind триггера '%s'" % trigger_kind, ""))
				continue
			if trigger.has("once") and typeof(trigger.get("once")) != TYPE_BOOL:
				errors.append(_err("bad_type", "floors", floor_id, room_file, "triggers[%d].once" % index, "once должен быть bool", ""))
			var trigger_rect := _parse_rect_px(trigger.get("rect", null), bounds_px, "triggers[%d].rect" % index, floor_id, room_file, errors)
			var trigger_ref := _text(trigger, "ref", "").strip_edges()
			var trigger_field := "triggers[%d]" % index
			if trigger_kind == "encounter":
				if trigger_ref.is_empty():
					errors.append(_err("missing_field", "floors", floor_id, room_file, "%s.ref" % trigger_field, "Триггер встречи должен ссылаться на encounters/<id>", ""))
				elif not trigger_ref.begins_with("floors/%s/encounters/" % floor_id) or not _safe_rel(trigger_ref):
					errors.append(_err("bad_ref", "floors", floor_id, room_file, "%s.ref" % trigger_field, "Некорректная ссылка встречи '%s'" % trigger_ref, "Формат: floors/%s/encounters/<id>" % floor_id))
				else:
					_load_encounter(base_dir, floor_id, trigger_ref, encounter_models, errors, check_files)
			elif trigger_kind == "trap" and not trigger_ref.is_empty():
				if not trigger_ref.begins_with("floors/%s/objects/" % floor_id) or not _safe_rel(trigger_ref):
					errors.append(_err("bad_ref", "floors", floor_id, room_file, "%s.ref" % trigger_field, "Некорректная ссылка объекта ловушки '%s'" % trigger_ref, "Формат: floors/%s/objects/<id>" % floor_id))
				elif check_files:
					var trap_obj_file := base_dir.path_join(trigger_ref + ".json")
					if not FileAccess.file_exists(trap_obj_file):
						errors.append(_err("file_not_found", "floors", floor_id, room_file, "%s.ref" % trigger_field, "Объект ловушки не найден: %s" % trigger_ref, ""))
					else:
						var trap_read := _read_json(trap_obj_file)
						if not bool(trap_read["ok"]) or typeof(trap_read["data"]) != TYPE_DICTIONARY:
							errors.append(_err(String(trap_read["code"]), "floors", floor_id, trap_obj_file, "", String(trap_read["message"]), ""))
						elif _text(trap_read["data"] as Dictionary, "type", "") != "trap":
							errors.append(_err("bad_ref", "floors", floor_id, room_file, "%s.ref" % trigger_field, "Триггер ловушки ссылается на объект '%s' с type != trap" % trigger_ref, "Используйте объект type: trap"))
			elif not trigger_ref.is_empty() and not _safe_rel(trigger_ref):
				errors.append(_err("bad_ref", "floors", floor_id, room_file, "%s.ref" % trigger_field, "Некорректная ссылка триггера '%s'" % trigger_ref, ""))
			var trigger_grants := _typed_object_field(trigger, "grants", "%s.grants" % trigger_field, floor_id, room_file, errors, trigger_id)
			var trigger_grants_flags := _validated_string_array(trigger_grants, "flags", "%s.grants.flags" % trigger_field, floor_id, room_file, errors)
			for raw_gkey in trigger_grants.keys():
				if String(raw_gkey) != "flags":
					errors.append(_err("unsupported_field", "floors", floor_id, room_file, "%s.grants.%s" % [trigger_field, String(raw_gkey)], "Триггер поддерживает только grants.flags", ""))
			var trigger_skip_flags := _validated_string_array(trigger, "skip_if_flags", "%s.skip_if_flags" % trigger_field, floor_id, room_file, errors)
			var trigger_message := ""
			if trigger.has("message") and trigger.get("message") != null:
				if typeof(trigger.get("message")) != TYPE_STRING:
					errors.append(_err("bad_type", "floors", floor_id, room_file, "%s.message" % trigger_field, "message триггера должен быть строкой", ""))
				else:
					trigger_message = String(trigger.get("message")).strip_edges()
			triggers.append({
				"id": trigger_id,
				"kind": trigger_kind,
				"rect": trigger_rect,
				"ref": trigger_ref,
				"once": bool(trigger.get("once", true)),
				"message": trigger_message,
				"grants_flags": trigger_grants_flags,
				"skip_if_flags": trigger_skip_flags,
			})
	# Переходы (exits)
	var exits: Array = []
	var seen_exit_ids := {}
	var raw_exits: Variant = room_raw.get("exits", [])
	if typeof(raw_exits) != TYPE_ARRAY:
		errors.append(_err("bad_type", "floors", floor_id, room_file, "exits", "exits должен быть массивом", ""))
	else:
		for index in range((raw_exits as Array).size()):
			var exit_raw: Variant = (raw_exits as Array)[index]
			if typeof(exit_raw) != TYPE_DICTIONARY:
				errors.append(_err("bad_type", "floors", floor_id, room_file, "exits[%d]" % index, "Переход должен быть объектом", ""))
				continue
			var exit: Dictionary = exit_raw
			var exit_id := _text(exit, "id", "").strip_edges()
			var field := "exits[%d]" % index
			if not _is_slug(exit_id):
				errors.append(_err("bad_id", "floors", floor_id, room_file, "%s.id" % field, "Некорректный id перехода '%s'" % exit_id, ""))
				continue
			if seen_exit_ids.has(exit_id):
				errors.append(_err("duplicate_id", "floors", floor_id, room_file, "%s.id" % field, "Дублирующийся id перехода '%s'" % exit_id, ""))
				continue
			seen_exit_ids[exit_id] = true
			var exit_kind := _text(exit, "kind", "zone").strip_edges()
			if not ALLOWED_EXIT_KINDS.has(exit_kind):
				errors.append(_err("bad_type", "floors", floor_id, room_file, "%s.kind" % field, "Недопустимый kind перехода '%s'" % exit_kind, ""))
			var exit_rect := _parse_rect_px(exit.get("rect", null), bounds_px, "%s.rect" % field, floor_id, room_file, errors)
			if exit_rect.size.x <= 0.0 or exit_rect.size.y <= 0.0:
				errors.append(_err("bad_value", "floors", floor_id, room_file, "%s.rect" % field, "Переход '%s' имеет пустой rect" % exit_id, ""))
			var requires_flags := _string_array(_dict(exit.get("requires", {})).get("flags", []))
			var to_room_ref := _text(exit, "to_room_ref", "").strip_edges()
			var to_floor_ref := _text(exit, "to_floor_ref", "").strip_edges()
			if not to_room_ref.is_empty() and not _safe_rel(to_room_ref):
				errors.append(_err("bad_ref", "floors", floor_id, room_file, "%s.to_room_ref" % field, "Некорректная ссылка to_room_ref '%s'" % to_room_ref, ""))
			if not to_floor_ref.is_empty() and not _safe_rel(to_floor_ref):
				errors.append(_err("bad_ref", "floors", floor_id, room_file, "%s.to_floor_ref" % field, "Некорректная ссылка to_floor_ref '%s'" % to_floor_ref, ""))
			exits.append({
				"id": exit_id,
				"title": _text(exit, "title", ""),
				"kind": exit_kind,
				"rect": exit_rect,
				"to_room_ref": to_room_ref,
				"to_room_id": _ref_id(to_room_ref),
				"to_spawn_id": _text(exit, "to_spawn_id", "").strip_edges(),
				"to_floor_ref": to_floor_ref,
				"to_floor_id": _ref_id(to_floor_ref),
				"requires_flags": requires_flags,
				"blocked_message": _text(exit, "blocked_message", ""),
			})
	# Визуальные пропсы (декорации без взаимодействия)
	var props: Array = []
	var raw_props: Variant = room_raw.get("props", [])
	var env_sprites: Dictionary = env_model.get("sprites", {})
	if typeof(raw_props) != TYPE_ARRAY:
		errors.append(_err("bad_type", "floors", floor_id, room_file, "props", "props должен быть массивом", ""))
	else:
		for index in range((raw_props as Array).size()):
			var prop_raw: Variant = (raw_props as Array)[index]
			if typeof(prop_raw) != TYPE_DICTIONARY:
				errors.append(_err("bad_type", "floors", floor_id, room_file, "props[%d]" % index, "Проп должен быть объектом", ""))
				continue
			var prop: Dictionary = prop_raw
			var sprite_key := _text(prop, "sprite", "").strip_edges()
			if not env_sprites.has(sprite_key):
				errors.append(_err("unknown_sprite", "floors", floor_id, room_file, "props[%d].sprite" % index, "Спрайт '%s' отсутствует в окружении" % sprite_key, "Добавьте спрайт в environment.sprites"))
			var point: Variant = _parse_point(prop, bounds_px, "props[%d]" % index, floor_id, room_file, errors)
			if point != null:
				props.append({"sprite_key": sprite_key, "position": point})
	var room_model := {
		"id": room_id,
		"ref": room_ref,
		"floor_id": floor_id,
		"floor_ref": "floors/%s" % floor_id,
		"title": _text(room_raw, "title", ""),
		"description": _text(room_raw, "description", ""),
		"kind": room_kind,
		"size": {"w": width_tiles, "h": height_tiles},
		"bounds_px": bounds_px,
		"layers": {
			"ground": {"fill": ground_fill, "patches": ground_patches},
			"decor": {"tiles": decor_tiles},
		},
		"solids": solids,
		"spawns": spawns,
		"objects": room_objects,
		"npcs": room_npcs,
		"props": props,
		"exits": exits,
		"triggers": triggers,
	}
	return room_model

func _validate_room_placements(base_dir: String, floor_id: String, room_id: String, room_file: String, room_raw: Dictionary, list_key: String, ref_prefix: String, models: Dictionary, env_model: Dictionary, bounds_px: Rect2, encounter_models: Dictionary, valid_room_refs: Array, check_files: bool, errors: Array) -> Array:
	var placed: Array = []
	var raw_list: Variant = room_raw.get(list_key, [])
	if typeof(raw_list) != TYPE_ARRAY:
		errors.append(_err("bad_type", "floors", floor_id, room_file, list_key, "%s должен быть массивом" % list_key, ""))
		return placed
	var env_sprites: Dictionary = env_model.get("sprites", {})
	for index in range((raw_list as Array).size()):
		var item_raw: Variant = (raw_list as Array)[index]
		var field := "%s[%d]" % [list_key, index]
		if typeof(item_raw) != TYPE_DICTIONARY:
			errors.append(_err("bad_type", "floors", floor_id, room_file, field, "Элемент должен быть объектом", ""))
			continue
		var item: Dictionary = item_raw
		var ref := _text(item, "ref", "").strip_edges()
		if ref.is_empty() or not _safe_rel(ref) or not ref.begins_with(ref_prefix):
			errors.append(_err("bad_ref", "floors", floor_id, room_file, "%s.ref" % field, "Некорректная ссылка '%s' (ожидается %s<id>)" % [ref, ref_prefix], ""))
			continue
		var def_id := _ref_id(ref)
		var def_file := base_dir.path_join(ref + ".json")
		var model := {}
		if models.has(def_id):
			model = models[def_id]
		else:
			if not _path_exists(def_file, check_files):
				errors.append(_err("file_not_found", "floors", floor_id, def_file, "%s.ref" % field, "Файл '%s' не найден" % ref, "Создайте %s.json" % ref))
				continue
			var read := _read_json(def_file)
			if not bool(read["ok"]) or typeof(read["data"]) != TYPE_DICTIONARY:
				errors.append(_err(String(read["code"]), "floors", floor_id, def_file, "", String(read["message"]), ""))
				continue
			var raw_def: Dictionary = read["data"]
			if list_key == "objects":
				model = _build_object_model(base_dir, floor_id, def_id, ref, def_file, raw_def, env_sprites, encounter_models, valid_room_refs, check_files, errors)
			else:
				model = _build_npc_model(base_dir, floor_id, def_id, ref, def_file, raw_def, env_sprites, encounter_models, valid_room_refs, check_files, errors)
			if model.is_empty():
				continue
			models[def_id] = model
		var point: Variant = _parse_point(item, bounds_px, field, floor_id, room_file, errors)
		if point == null:
			continue
		var placed_entry := model.duplicate(true)
		placed_entry["placement_id"] = "%s@%s" % [def_id, room_id]
		placed_entry["position"] = point
		placed_entry["room_ref"] = "floors/%s/rooms/%s" % [floor_id, room_id]
		placed.append(placed_entry)
	return placed

# --- Объекты / NPC / встречи / награды -----------------------------------------------

func _build_object_model(base_dir: String, floor_id: String, object_id: String, ref: String, def_file: String, raw: Dictionary, env_sprites: Dictionary, encounter_models: Dictionary, valid_room_refs: Array, check_files: bool, errors: Array) -> Dictionary:
	_check_schema(raw, "floors", floor_id, def_file, errors)
	if _text(raw, "id", "").strip_edges() != object_id:
		errors.append(_err("bad_id", "floors", floor_id, def_file, "id", "id объекта '%s' не совпадает с '%s'" % [_text(raw, "id", ""), object_id], ""))
	var object_type := _text(raw, "type", "").strip_edges()
	if not ALLOWED_OBJECT_TYPES.has(object_type):
		errors.append(_err("bad_type", "floors", floor_id, def_file, "type", "Недопустимый type объекта '%s'" % object_type, ""))
	_require_text(raw, "name", "floors", floor_id, def_file, errors)
	var sprite_key := _text(raw, "sprite_key", "").strip_edges()
	if not sprite_key.is_empty() and not env_sprites.has(sprite_key):
		errors.append(_err("unknown_sprite", "floors", floor_id, def_file, "sprite_key", "Спрайт '%s' отсутствует в окружении" % sprite_key, ""))
	var expected_persistence := "floors/%s/objects/%s" % [floor_id, object_id]
	var persistence_id := _text(raw, "persistence_id", "").strip_edges()
	if persistence_id != expected_persistence:
		errors.append(_err("bad_persistence_id", "floors", floor_id, def_file, "persistence_id", "persistence_id объекта должен быть '%s' (получено '%s')" % [expected_persistence, persistence_id], "Канонический ключ сохранения состояния (Save v3)"))
	var interaction := _validate_interaction(base_dir, raw, "objects", floor_id, object_id, def_file, valid_room_refs, check_files, encounter_models, errors)
	var state := {}
	if raw.has("state"):
		if typeof(raw.get("state")) != TYPE_DICTIONARY:
			errors.append(_err("bad_type", "floors", floor_id, def_file, "state", "state должен быть объектом", ""))
		else:
			state = raw.get("state") as Dictionary
	# Этап 7a: привязка объекта к точке хаба data/hub_locations.json (опционально).
	var hub_location_id := ""
	if raw.has("hub_location_id") and raw.get("hub_location_id") != null:
		if typeof(raw.get("hub_location_id")) != TYPE_STRING:
			errors.append(_err("bad_type", "floors", floor_id, def_file, "hub_location_id", "hub_location_id должен быть строкой", "Формат: id точки из data/hub_locations.json (например, hub_tavern)"))
		else:
			hub_location_id = String(raw.get("hub_location_id")).strip_edges()
			if not hub_location_id.is_empty() and not _is_slug(hub_location_id):
				errors.append(_err("bad_id", "floors", floor_id, def_file, "hub_location_id", "Некорректный hub_location_id '%s'" % hub_location_id, "slug [a-z0-9_], до 64 символов"))
				hub_location_id = ""
	var model := {
		"kind": "object",
		"id": object_id,
		"ref": ref,
		"type": object_type,
		"name": _text(raw, "name", ""),
		"description": _text(raw, "description", ""),
		"sprite_key": sprite_key,
		"persistence_id": persistence_id,
		"state_initial": _text(state, "initial", "ready"),
		"hub_location_id": hub_location_id,
		"interaction": interaction,
	}
	return model

func _build_npc_model(base_dir: String, floor_id: String, npc_id: String, ref: String, def_file: String, raw: Dictionary, env_sprites: Dictionary, encounter_models: Dictionary, valid_room_refs: Array, check_files: bool, errors: Array) -> Dictionary:
	_check_schema(raw, "floors", floor_id, def_file, errors)
	if _text(raw, "id", "").strip_edges() != npc_id:
		errors.append(_err("bad_id", "floors", floor_id, def_file, "id", "id NPC '%s' не совпадает с '%s'" % [_text(raw, "id", ""), npc_id], ""))
	_require_text(raw, "name", "floors", floor_id, def_file, errors)
	var npc_kind := _text(raw, "kind", "").strip_edges()
	if not ALLOWED_NPC_KINDS.has(npc_kind):
		errors.append(_err("bad_type", "floors", floor_id, def_file, "kind", "Недопустимый kind NPC '%s'" % npc_kind, ""))
	var sprite_key := _text(raw, "sprite_key", "").strip_edges()
	if not sprite_key.is_empty() and not env_sprites.has(sprite_key):
		errors.append(_err("unknown_sprite", "floors", floor_id, def_file, "sprite_key", "Спрайт '%s' отсутствует в окружении" % sprite_key, ""))
	var expected_persistence := "floors/%s/npcs/%s" % [floor_id, npc_id]
	var persistence_id := _text(raw, "persistence_id", "").strip_edges()
	if persistence_id != expected_persistence:
		errors.append(_err("bad_persistence_id", "floors", floor_id, def_file, "persistence_id", "persistence_id NPC должен быть '%s' (получено '%s')" % [expected_persistence, persistence_id], "Канонический ключ сохранения состояния (Save v3)"))
	var interaction := _validate_interaction(base_dir, raw, "npcs", floor_id, npc_id, def_file, valid_room_refs, check_files, encounter_models, errors)
	var schedule: Array = []
	var raw_schedule: Variant = raw.get("schedule", [])
	if typeof(raw_schedule) != TYPE_ARRAY:
		errors.append(_err("bad_type", "floors", floor_id, def_file, "schedule", "schedule должен быть массивом", ""))
	else:
		for index in range((raw_schedule as Array).size()):
			var entry_raw: Variant = (raw_schedule as Array)[index]
			if typeof(entry_raw) != TYPE_DICTIONARY:
				errors.append(_err("bad_type", "floors", floor_id, def_file, "schedule[%d]" % index, "Элемент расписания должен быть объектом", ""))
				continue
			var entry: Dictionary = entry_raw
			var room_ref := _text(entry, "room_ref", "").strip_edges()
			if not room_ref.is_empty():
				if not room_ref.begins_with("floors/%s/rooms/" % floor_id):
					errors.append(_err("bad_ref", "floors", floor_id, def_file, "schedule[%d].room_ref" % index, "Расписание ссылается на комнату другой локации '%s'" % room_ref, ""))
				elif not valid_room_refs.has(room_ref):
					errors.append(_err("unknown_ref", "floors", floor_id, def_file, "schedule[%d].room_ref" % index, "Расписание ссылается на несуществующую комнату '%s'" % room_ref, ""))
			schedule.append({"phase": _text(entry, "phase", "any"), "room_ref": room_ref, "activity": _text(entry, "activity", "idle")})
	var behavior := {}
	if raw.has("behavior"):
		if typeof(raw.get("behavior")) != TYPE_DICTIONARY:
			errors.append(_err("bad_type", "floors", floor_id, def_file, "behavior", "behavior должен быть объектом", ""))
		else:
			behavior = raw.get("behavior") as Dictionary
	var model := {
		"kind": "npc",
		"id": npc_id,
		"ref": ref,
		"npc_kind": npc_kind,
		"name": _text(raw, "name", ""),
		"title": _text(raw, "title", ""),
		"description": _text(raw, "description", ""),
		"sprite_key": sprite_key,
		"persistence_id": persistence_id,
		"interaction": interaction,
		"schedule": schedule,
		"behavior": {"mode": _text(behavior, "mode", "idle"), "wander": bool(behavior.get("wander", false))},
	}
	return model

func _validate_interaction(base_dir: String, raw: Dictionary, _section: String, floor_id: String, entity_id: String, file: String, valid_room_refs: Array, check_files: bool, encounter_models: Dictionary, errors: Array) -> Dictionary:
	var interaction := {}
	if not raw.has("interaction"):
		errors.append(_err("missing_field", "floors", floor_id, file, "interaction", "Не описан блок interaction для '%s'" % entity_id, ""))
		return {}
	if typeof(raw.get("interaction")) != TYPE_DICTIONARY:
		errors.append(_err("bad_type", "floors", floor_id, file, "interaction", "interaction должен быть объектом", ""))
		return {}
	interaction = raw.get("interaction") as Dictionary
	if interaction.is_empty():
		errors.append(_err("missing_field", "floors", floor_id, file, "interaction", "Блок interaction пуст для '%s'" % entity_id, ""))
		return {}
	var prompt := _text(interaction, "prompt", "").strip_edges()
	if prompt.is_empty():
		errors.append(_err("missing_field", "floors", floor_id, file, "interaction.prompt", "Пустой interaction.prompt у '%s'" % entity_id, ""))
	var action := _text(interaction, "action", "").strip_edges()
	if not ALLOWED_OBJECT_ACTIONS.has(action):
		errors.append(_err("bad_type", "floors", floor_id, file, "interaction.action", "Недопустимое действие '%s' у '%s'" % [action, entity_id], ""))
	var requires := _typed_object_field(interaction, "requires", "interaction.requires", floor_id, file, errors, entity_id)
	if not requires.is_empty():
		for raw_key in requires.keys():
			if not ["flags", "flag"].has(String(raw_key)):
				errors.append(_err("unsupported_field", "floors", floor_id, file, "interaction.requires.%s" % String(raw_key), "Неподдерживаемое условие '%s' (доступны flags)" % String(raw_key), ""))
	var requires_flags := _validated_string_array(requires, "flags", "interaction.requires.flags", floor_id, file, errors)
	if requires.has("flag") and typeof(requires.get("flag")) != TYPE_STRING:
		errors.append(_err("bad_type", "floors", floor_id, file, "interaction.requires.flag", "flag должно быть строкой", ""))
	var single_flag := _text(requires, "flag", "").strip_edges()
	if not single_flag.is_empty() and not requires_flags.has(single_flag):
		requires_flags.append(single_flag)
	var grants := _typed_object_field(interaction, "grants", "interaction.grants", floor_id, file, errors, entity_id)
	var grant_flags := _validated_string_array(grants, "flags", "interaction.grants.flags", floor_id, file, errors)
	var reward_ref := ""
	if grants.has("reward_ref") and grants.get("reward_ref") != null:
		if typeof(grants.get("reward_ref")) != TYPE_STRING:
			errors.append(_err("bad_type", "floors", floor_id, file, "interaction.grants.reward_ref", "reward_ref должен быть строкой или null", ""))
		else:
			reward_ref = String(grants.get("reward_ref")).strip_edges()
			if not reward_ref.is_empty():
				if not _safe_rel(reward_ref) or not reward_ref.begins_with("floors/%s/rewards/" % floor_id):
					errors.append(_err("bad_ref", "floors", floor_id, file, "interaction.grants.reward_ref", "Некорректная ссылка награды '%s'" % reward_ref, "Формат: floors/%s/rewards/<id>" % floor_id))
					reward_ref = ""
				elif check_files and not FileAccess.file_exists(base_dir.path_join(reward_ref + ".json")):
					errors.append(_err("file_not_found", "floors", floor_id, file, "interaction.grants.reward_ref", "Файл награды не найден: %s" % reward_ref, "Создайте rewards/<id>.json"))
	var grant_keys: Array = grants.keys()
	for raw_key in grant_keys:
		var gkey := String(raw_key)
		if not ["flags", "reward_ref"].has(gkey):
			errors.append(_err("unsupported_field", "floors", floor_id, file, "interaction.grants.%s" % gkey, "Неподдерживаемая награда '%s' (доступны flags и reward_ref)" % gkey, ""))
	# travel_to (опционально): переход на другую локацию при взаимодействии (Врата и т.п.).
	var travel_to := ""
	if interaction.has("travel_to") and interaction.get("travel_to") != null:
		if typeof(interaction.get("travel_to")) != TYPE_STRING:
			errors.append(_err("bad_type", "floors", floor_id, file, "interaction.travel_to", "travel_to должен быть строкой или null", ""))
		else:
			travel_to = String(interaction.get("travel_to")).strip_edges()
			if not travel_to.is_empty():
				var travel_parts := travel_to.split("/", true)
				if not _safe_rel(travel_to) or travel_parts.size() != 2 or String(travel_parts[0]) != "floors" or not _is_slug(String(travel_parts[1])):
					errors.append(_err("bad_ref", "floors", floor_id, file, "interaction.travel_to", "Некорректная ссылка перехода '%s'" % travel_to, "Формат: floors/<floor_id>"))
					travel_to = ""
				elif check_files and not FileAccess.file_exists(base_dir.path_join(travel_to).path_join("floor.json")):
					errors.append(_err("file_not_found", "floors", floor_id, file, "interaction.travel_to", "Целевая локация '%s' не найдена" % travel_to, "Создайте floors/<floor_id>/floor.json"))
	# save_point (опционально): взаимодействие — точка сохранения.
	var save_point := false
	if interaction.has("save_point"):
		if typeof(interaction.get("save_point")) != TYPE_BOOL:
			errors.append(_err("bad_type", "floors", floor_id, file, "interaction.save_point", "save_point должен быть bool", ""))
		else:
			save_point = bool(interaction.get("save_point"))
	var lines: Array = []
	if not interaction.has("lines") or interaction.get("lines") == null:
		errors.append(_err("missing_field", "floors", floor_id, file, "interaction.lines", "Для '%s' не заданы реплики-заглушки (lines)" % entity_id, "Добавьте хотя бы одну строку"))
	elif typeof(interaction.get("lines")) != TYPE_ARRAY:
		lines = _validated_string_array(interaction, "lines", "interaction.lines", floor_id, file, errors)
	else:
		lines = _validated_string_array(interaction, "lines", "interaction.lines", floor_id, file, errors)
		if lines.is_empty():
			errors.append(_err("missing_field", "floors", floor_id, file, "interaction.lines", "Для '%s' не заданы реплики-заглушки (lines)" % entity_id, "Добавьте хотя бы одну строку"))
	var repeat_lines := _validated_string_array(interaction, "repeat_lines", "interaction.repeat_lines", floor_id, file, errors)
	if interaction.has("starts_encounter_ref") and typeof(interaction.get("starts_encounter_ref")) != TYPE_STRING and interaction.get("starts_encounter_ref") != null:
		errors.append(_err("bad_type", "floors", floor_id, file, "interaction.starts_encounter_ref", "starts_encounter_ref должен быть строкой или null", ""))
	var starts_encounter := _text(interaction, "starts_encounter_ref", "").strip_edges()
	if not starts_encounter.is_empty():
		if not starts_encounter.begins_with("floors/%s/encounters/" % floor_id):
			errors.append(_err("bad_ref", "floors", floor_id, file, "interaction.starts_encounter_ref", "Некорректная ссылка встречи '%s'" % starts_encounter, ""))
		else:
			_load_encounter(base_dir, floor_id, starts_encounter, encounter_models, errors, check_files)
	if interaction.has("opens_room_ref") and typeof(interaction.get("opens_room_ref")) != TYPE_STRING and interaction.get("opens_room_ref") != null:
		errors.append(_err("bad_type", "floors", floor_id, file, "interaction.opens_room_ref", "opens_room_ref должен быть строкой или null", ""))
	var opens_room_ref := _text(interaction, "opens_room_ref", "").strip_edges()
	if not opens_room_ref.is_empty():
		if not opens_room_ref.begins_with("floors/%s/rooms/" % floor_id):
			errors.append(_err("bad_ref", "floors", floor_id, file, "interaction.opens_room_ref", "Некорректная ссылка комнаты '%s'" % opens_room_ref, ""))
		elif not valid_room_refs.has(opens_room_ref):
			errors.append(_err("unknown_ref", "floors", floor_id, file, "interaction.opens_room_ref", "Комната открытия '%s' не найдена в floor.rooms" % opens_room_ref, ""))
	if interaction.has("starts_dialogue_ref") and typeof(interaction.get("starts_dialogue_ref")) != TYPE_STRING and interaction.get("starts_dialogue_ref") != null:
		errors.append(_err("bad_type", "floors", floor_id, file, "interaction.starts_dialogue_ref", "starts_dialogue_ref должен быть строкой или null", ""))
	var starts_dialogue_ref := _text(interaction, "starts_dialogue_ref", "").strip_edges()
	if not starts_dialogue_ref.is_empty():
		if not _safe_rel(starts_dialogue_ref):
			errors.append(_err("bad_ref", "floors", floor_id, file, "interaction.starts_dialogue_ref", "Некорректная ссылка диалога '%s'" % starts_dialogue_ref, ""))
		elif check_files and not FileAccess.file_exists(base_dir.path_join(starts_dialogue_ref)) and not FileAccess.file_exists(base_dir.path_join(starts_dialogue_ref + ".json")):
			errors.append(_err("file_not_found", "floors", floor_id, file, "interaction.starts_dialogue_ref", "Файл диалога не найден: %s" % starts_dialogue_ref, ""))
	return {
		"prompt": prompt,
		"action": action,
		"requires_flags": requires_flags,
		"consumes": bool(interaction.get("consumes", false)),
		"grants_flags": grant_flags,
		"reward_ref": reward_ref,
		"travel_to": travel_to,
		"save_point": save_point,
		"lines": lines,
		"repeat_lines": repeat_lines,
		"opens_room_ref": opens_room_ref,
		"starts_dialogue_ref": starts_dialogue_ref,
		"starts_encounter_ref": starts_encounter,
	}

func _load_encounter(base_dir: String, floor_id: String, ref: String, models: Dictionary, errors: Array, check_files: bool) -> Dictionary:
	var encounter_id := _ref_id(ref)
	if models.has(encounter_id):
		return models[encounter_id]
	var file := base_dir.path_join(ref + ".json")
	if not _path_exists(file, check_files):
		errors.append(_err("file_not_found", "floors", floor_id, file, "encounters", "Файл встречи '%s' не найден" % ref, ""))
		return {}
	var read := _read_json(file)
	if not bool(read["ok"]) or typeof(read["data"]) != TYPE_DICTIONARY:
		errors.append(_err(String(read["code"]), "floors", floor_id, file, "", String(read["message"]), ""))
		return {}
	var raw: Dictionary = read["data"]
	_check_schema(raw, "floors", floor_id, file, errors)
	if _text(raw, "id", "").strip_edges() != encounter_id:
		errors.append(_err("bad_id", "floors", floor_id, file, "id", "id встречи '%s' не совпадает с '%s'" % [_text(raw, "id", ""), encounter_id], ""))
	var waves: Variant = raw.get("waves", null)
	if typeof(waves) != TYPE_ARRAY or (waves as Array).is_empty():
		errors.append(_err("missing_field", "floors", floor_id, file, "waves", "Встреча '%s' должна содержать непустой waves[]" % encounter_id, ""))
	else:
		for index in range((waves as Array).size()):
			var wave: Variant = (waves as Array)[index]
			if typeof(wave) != TYPE_DICTIONARY:
				errors.append(_err("bad_type", "floors", floor_id, file, "waves[%d]" % index, "Волна встречи должна быть объектом", ""))
				continue
			var entries: Variant = (wave as Dictionary).get("entries", null)
			if typeof(entries) != TYPE_ARRAY or (entries as Array).is_empty():
				errors.append(_err("missing_field", "floors", floor_id, file, "waves[%d].entries" % index, "В волне нет entries[]", ""))
				continue
			for e_index in range((entries as Array).size()):
				var entry: Variant = (entries as Array)[e_index]
				var entry_field := "waves[%d].entries[%d]" % [index, e_index]
				if typeof(entry) != TYPE_DICTIONARY:
					errors.append(_err("bad_type", "floors", floor_id, file, entry_field, "Противник встречи должен быть объектом", ""))
					continue
				var entry_dict: Dictionary = entry
				var creature_ref := _text(entry_dict, "creature_ref", "").strip_edges()
				if creature_ref.is_empty():
					errors.append(_err("missing_field", "floors", floor_id, file, "%s.creature_ref" % entry_field, "У противника не указан creature_ref", "Формат: creatures/<creature_id> (этап 2B/4)"))
				elif not creature_ref.begins_with(ALLOWED_CREATURE_REF_PREFIX) or not _safe_rel(creature_ref):
					errors.append(_err("bad_ref", "floors", floor_id, file, "%s.creature_ref" % entry_field, "Некорректная ссылка существа '%s'" % creature_ref, "Формат: creatures/<creature_id>"))
				elif check_files and not FileAccess.file_exists(base_dir.path_join(creature_ref).path_join("creature.json")):
					errors.append(_err("unknown_ref", "floors", floor_id, file, "%s.creature_ref" % entry_field, "Существо '%s' не найдено в content/creatures/" % creature_ref, "Добавьте content/creatures/<id>/creature.json"))
				if entry_dict.has("count") and (not _is_number_value(entry_dict.get("count"))):
					errors.append(_err("bad_type", "floors", floor_id, file, "%s.count" % entry_field, "count должен быть числом", ""))
				elif entry_dict.has("count"):
					var count_value := int(_num(entry_dict.get("count"), 0.0))
					if count_value < 1 or count_value > 12:
						errors.append(_err("bad_value", "floors", floor_id, file, "%s.count" % entry_field, "count должен быть в диапазоне 1..12", ""))
				var entry_variant := ""
				if entry_dict.has("variant") and entry_dict.get("variant") != null:
					if typeof(entry_dict.get("variant")) != TYPE_STRING or String(entry_dict.get("variant")).strip_edges().is_empty():
						errors.append(_err("bad_value", "floors", floor_id, file, "%s.variant" % entry_field, "variant должен быть непустой строкой", ""))
					else:
						entry_variant = String(entry_dict.get("variant")).strip_edges()
						if creature_ref.begins_with(ALLOWED_CREATURE_REF_PREFIX) and _safe_rel(creature_ref) and check_files and FileAccess.file_exists(base_dir.path_join(creature_ref).path_join("creature.json")):
							if not _creature_has_variant(base_dir, creature_ref, entry_variant):
								errors.append(_err("unknown_ref", "floors", floor_id, file, "%s.variant" % entry_field, "Вариант '%s' не найден у существа '%s'" % [entry_variant, creature_ref], "Добавьте вариант в variants[] существа"))
				if entry_dict.has("level") and not _is_number_value(entry_dict.get("level")):
					errors.append(_err("bad_type", "floors", floor_id, file, "%s.level" % entry_field, "level должен быть числом", ""))
				elif entry_dict.has("level"):
					var entry_level := int(_num(entry_dict.get("level"), 0.0))
					if entry_level < 1 or entry_level > 99:
						errors.append(_err("bad_value", "floors", floor_id, file, "%s.level" % entry_field, "level должен быть в диапазоне 1..99", ""))
	if raw.has("level") and not _is_number_value(raw.get("level")):
		errors.append(_err("bad_type", "floors", floor_id, file, "level", "level встречи должен быть числом", ""))
	elif raw.has("level"):
		var encounter_level := int(_num(raw.get("level"), 0.0))
		if encounter_level < 1 or encounter_level > 99:
			errors.append(_err("bad_value", "floors", floor_id, file, "level", "level встречи должен быть в диапазоне 1..99", ""))
	# on_victory: последствия победы (флаги/награда/завершение этажа) — данные этапа 4.
	var on_victory := {}
	if raw.has("on_victory") and raw.get("on_victory") != null:
		if typeof(raw.get("on_victory")) != TYPE_DICTIONARY:
			errors.append(_err("bad_type", "floors", floor_id, file, "on_victory", "on_victory должен быть объектом", ""))
		else:
			var victory_raw: Dictionary = raw.get("on_victory") as Dictionary
			var victory_flags := _validated_string_array(victory_raw, "flags", "on_victory.flags", floor_id, file, errors)
			var victory_reward := ""
			if victory_raw.has("reward_ref") and victory_raw.get("reward_ref") != null:
				if typeof(victory_raw.get("reward_ref")) != TYPE_STRING:
					errors.append(_err("bad_type", "floors", floor_id, file, "on_victory.reward_ref", "reward_ref должен быть строкой", ""))
				else:
					victory_reward = String(victory_raw.get("reward_ref")).strip_edges()
					if not victory_reward.is_empty():
						if not _safe_rel(victory_reward) or not victory_reward.begins_with("floors/%s/rewards/" % floor_id):
							errors.append(_err("bad_ref", "floors", floor_id, file, "on_victory.reward_ref", "Некорректная ссылка награды '%s'" % victory_reward, "Формат: floors/%s/rewards/<id>" % floor_id))
							victory_reward = ""
						elif check_files and not FileAccess.file_exists(base_dir.path_join(victory_reward + ".json")):
							errors.append(_err("file_not_found", "floors", floor_id, file, "on_victory.reward_ref", "Файл награды не найден: %s" % victory_reward, ""))
			var victory_cleared := false
			if victory_raw.has("floor_cleared"):
				if typeof(victory_raw.get("floor_cleared")) != TYPE_BOOL:
					errors.append(_err("bad_type", "floors", floor_id, file, "on_victory.floor_cleared", "floor_cleared должен быть bool", ""))
				else:
					victory_cleared = bool(victory_raw.get("floor_cleared"))
			for raw_vkey in victory_raw.keys():
				if not ["flags", "reward_ref", "floor_cleared"].has(String(raw_vkey)):
					errors.append(_err("unsupported_field", "floors", floor_id, file, "on_victory.%s" % String(raw_vkey), "on_victory поддерживает flags, reward_ref, floor_cleared", ""))
			on_victory = {"flags": victory_flags, "reward_ref": victory_reward, "floor_cleared": victory_cleared}
	if raw.has("trigger") and raw.get("trigger") != null and typeof(raw.get("trigger")) != TYPE_DICTIONARY:
		errors.append(_err("bad_type", "floors", floor_id, file, "trigger", "trigger встречи должен быть объектом", ""))
	var model := {
		"kind": "encounter",
		"id": encounter_id,
		"ref": ref,
		"title": _text(raw, "title", ""),
		"level": int(_num(raw.get("level", 0), 0.0)),
		"trigger": raw.get("trigger", {}).duplicate(true) if typeof(raw.get("trigger", {})) == TYPE_DICTIONARY else {},
		"battle": raw.get("battle", {}).duplicate(true) if typeof(raw.get("battle", {})) == TYPE_DICTIONARY else {},
		"on_victory": on_victory,
		"once": bool(raw.get("once", true)),
		"waves": (waves as Array).duplicate(true) if typeof(waves) == TYPE_ARRAY else [],
		"seed_salt": _text(raw, "seed_salt", ""),
	}
	models[encounter_id] = model
	return model

func _load_reward(base_dir: String, floor_id: String, ref: String, models: Dictionary, errors: Array, check_files: bool) -> Dictionary:
	var reward_id := _ref_id(ref)
	if models.has(reward_id):
		return models[reward_id]
	var file := base_dir.path_join(ref + ".json")
	if not _path_exists(file, check_files):
		errors.append(_err("file_not_found", "floors", floor_id, file, "rewards", "Файл награды '%s' не найден" % ref, ""))
		return {}
	var read := _read_json(file)
	if not bool(read["ok"]) or typeof(read["data"]) != TYPE_DICTIONARY:
		errors.append(_err(String(read["code"]), "floors", floor_id, file, "", String(read["message"]), ""))
		return {}
	var raw: Dictionary = read["data"]
	_check_schema(raw, "floors", floor_id, file, errors)
	if _text(raw, "id", "").strip_edges() != reward_id:
		errors.append(_err("bad_id", "floors", floor_id, file, "id", "id награды '%s' не совпадает с '%s'" % [_text(raw, "id", ""), reward_id], ""))
	var reward_kind := _text(raw, "kind", "").strip_edges()
	if not ALLOWED_REWARD_KINDS.has(reward_kind):
		errors.append(_err("bad_type", "floors", floor_id, file, "kind", "Недопустимый kind награды '%s'" % reward_kind, ""))
	var entries: Variant = raw.get("entries", null)
	if typeof(entries) != TYPE_ARRAY or (entries as Array).is_empty():
		errors.append(_err("missing_field", "floors", floor_id, file, "entries", "Награда '%s' должна содержать непустой entries[]" % reward_id, ""))
	else:
		for index in range((entries as Array).size()):
			var entry: Variant = (entries as Array)[index]
			var field := "entries[%d]" % index
			if typeof(entry) != TYPE_DICTIONARY:
				errors.append(_err("bad_type", "floors", floor_id, file, field, "Элемент награды должен быть объектом", ""))
				continue
			var entry_dict: Dictionary = entry
			var keys: Array = entry_dict.keys()
			if keys.size() != 1:
				errors.append(_err("bad_value", "floors", floor_id, file, field, "Элемент награды должен содержать ровно один ключ (gold, seals, flag или item)", ""))
				continue
			var key := String(keys[0])
			if key == "gold" or key == "seals":
				if not _is_number_value(entry_dict.get(key)):
					errors.append(_err("bad_type", "floors", floor_id, file, "%s.%s" % [field, key], "%s должен быть числом" % key, ""))
				else:
					var gold_value := _num(entry_dict.get(key), -1.0)
					if gold_value < 0.0 or gold_value > 1000000.0 or float(int(gold_value)) != gold_value:
						errors.append(_err("bad_value", "floors", floor_id, file, "%s.%s" % [field, key], "%s должен быть целым в диапазоне 0..1000000" % key, ""))
			elif key == "flag":
				if typeof(entry_dict.get("flag")) != TYPE_STRING or not _is_slug(String(entry_dict.get("flag", ""))):
					errors.append(_err("bad_value", "floors", floor_id, file, "%s.flag" % field, "flag должен быть непустым slug [a-z0-9_]", ""))
			elif key == "item":
				var item: Variant = entry_dict.get("item")
				if typeof(item) != TYPE_DICTIONARY:
					errors.append(_err("bad_type", "floors", floor_id, file, "%s.item" % field, "item должен быть объектом {id, name, quantity, category}", ""))
				else:
					var item_dict: Dictionary = item
					var item_id := _text(item_dict, "id", "").strip_edges()
					if not _is_slug(item_id):
						errors.append(_err("bad_value", "floors", floor_id, file, "%s.item.id" % field, "Некорректный id предмета '%s'" % item_id, ""))
					var item_name := _text(item_dict, "name", "").strip_edges()
					if item_name.is_empty() or item_name.length() > 120:
						errors.append(_err("bad_value", "floors", floor_id, file, "%s.item.name" % field, "У предмета должно быть непустое имя (до 120 символов)", ""))
					if item_dict.has("quantity"):
						if not _is_number_value(item_dict.get("quantity")):
							errors.append(_err("bad_type", "floors", floor_id, file, "%s.item.quantity" % field, "quantity должен быть числом", ""))
						else:
							var quantity := _num(item_dict.get("quantity"), 0.0)
							if quantity < 1.0 or quantity > 99.0 or float(int(quantity)) != quantity:
								errors.append(_err("bad_value", "floors", floor_id, file, "%s.item.quantity" % field, "quantity должен быть целым в диапазоне 1..99", ""))
					if item_dict.has("category") and item_dict.get("category") != null:
						if typeof(item_dict.get("category")) != TYPE_STRING or not ALLOWED_REWARD_ITEM_CATEGORIES.has(String(item_dict.get("category"))):
							errors.append(_err("bad_value", "floors", floor_id, file, "%s.item.category" % field, "category должен быть одним из %s" % str(ALLOWED_REWARD_ITEM_CATEGORIES), ""))
			else:
				errors.append(_err("unsupported_field", "floors", floor_id, file, "%s.%s" % [field, key], "Неподдерживаемый тип награды '%s' (доступны gold, seals, flag, item)" % key, ""))
	var model := {
		"kind": "reward",
		"id": reward_id,
		"ref": ref,
		"title": _text(raw, "title", ""),
		"reward_kind": reward_kind,
		"entries": (entries as Array).duplicate(true) if typeof(entries) == TYPE_ARRAY else [],
		"once": bool(raw.get("once", true)),
	}
	models[reward_id] = model
	return model

# --- Помощники -----------------------------------------------------------------------

func _collect_floor_refs(registry, floor_id: String, floor_file: String, entity: Dictionary, key: String, prefix: String, errors: Array, check_files: bool = true) -> Array:
	var result: Array = []
	var raw_list: Variant = entity.get(key, [])
	if typeof(raw_list) != TYPE_ARRAY:
		errors.append(_err("bad_type", "floors", floor_id, floor_file, key, "%s должен быть массивом ссылок" % key, ""))
		return result
	var base_dir := String(registry.base_dir).trim_suffix("/")
	for index in range((raw_list as Array).size()):
		var raw_ref: Variant = (raw_list as Array)[index]
		if typeof(raw_ref) != TYPE_STRING or not _safe_rel(String(raw_ref)) or not String(raw_ref).begins_with(prefix):
			errors.append(_err("bad_ref", "floors", floor_id, floor_file, "%s[%d]" % [key, index], "Некорректная ссылка '%s' (ожидается %s<id>)" % [str(raw_ref), prefix], ""))
			continue
		var ref := String(raw_ref).strip_edges()
		if result.has(ref):
			errors.append(_err("duplicate_id", "floors", floor_id, floor_file, "%s[%d]" % [key, index], "Ссылка '%s' указана дважды" % ref, ""))
			continue
		var file := base_dir.path_join(ref + ".json")
		if check_files and not FileAccess.file_exists(file):
			errors.append(_err("file_not_found", "floors", floor_id, file, "%s[%d]" % [key, index], "Файл '%s' не найден" % ref, ""))
			continue
		result.append(ref)
	return result

func _parse_tile_rect(raw: Variant, field: String, floor_id: String, file: String, width_tiles: int, height_tiles: int, env_tiles: Dictionary, errors: Array, require_tile: bool = true) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		errors.append(_err("bad_type", "floors", floor_id, file, field, "Ожидается объект {rect, tile}", ""))
		return {}
	var source: Dictionary = raw
	var tile_id := _text(source, "tile", "").strip_edges()
	if require_tile or not tile_id.is_empty():
		if tile_id.is_empty():
			errors.append(_err("missing_field", "floors", floor_id, file, "%s.tile" % field, "Не указан тайл", ""))
		elif not env_tiles.is_empty() and not env_tiles.has(tile_id):
			errors.append(_err("unknown_tile", "floors", floor_id, file, "%s.tile" % field, "Тайл '%s' отсутствует в окружении" % tile_id, "Добавьте тайл в tileset.tiles окружения"))
	var rect_dict := _dict(source.get("rect", null))
	var x := int(_num(rect_dict.get("x", -1), -1.0))
	var y := int(_num(rect_dict.get("y", -1), -1.0))
	var w := int(_num(rect_dict.get("w", 0), 0.0))
	var h := int(_num(rect_dict.get("h", 0), 0.0))
	if rect_dict.is_empty() or w <= 0 or h <= 0:
		errors.append(_err("bad_value", "floors", floor_id, file, "%s.rect" % field, "Прямоугольник тайлов должен иметь w>0 и h>0", ""))
		return {}
	if x < 0 or y < 0 or x + w > width_tiles or y + h > height_tiles:
		errors.append(_err("out_of_bounds", "floors", floor_id, file, "%s.rect" % field, "Прямоугольник тайлов (%d,%d,%d,%d) выходит за размеры комнаты %dx%d" % [x, y, w, h, width_tiles, height_tiles], ""))
		return {}
	return {"tile": tile_id, "rect_tiles": Rect2i(x, y, w, h)}

func _parse_rect_px(raw: Variant, bounds_px: Rect2, field: String, floor_id: String, file: String, errors: Array) -> Rect2:
	if typeof(raw) != TYPE_DICTIONARY:
		errors.append(_err("bad_type", "floors", floor_id, file, field, "Ожидается объект {x, y, w, h} в пикселях", ""))
		return Rect2()
	var source: Dictionary = raw
	for key in ["x", "y", "w", "h"]:
		if not _has_number(source, key):
			errors.append(_err("bad_type", "floors", floor_id, file, "%s.%s" % [field, key], "Поле '%s' должно быть числом" % key, ""))
			return Rect2()
	var rect := Rect2(float(_num(source.get("x", 0), 0.0)), float(_num(source.get("y", 0), 0.0)), float(_num(source.get("w", 0), 0.0)), float(_num(source.get("h", 0), 0.0)))
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		errors.append(_err("bad_value", "floors", floor_id, file, field, "rect должен иметь w>0 и h>0", ""))
		return Rect2()
	if not bounds_px.encloses(rect):
		errors.append(_err("out_of_bounds", "floors", floor_id, file, field, "Прямоугольник (%.0f,%.0f,%.0f,%.0f) выходит за границы комнаты %.0fx%.0f" % [rect.position.x, rect.position.y, rect.size.x, rect.size.y, bounds_px.size.x, bounds_px.size.y], ""))
		return Rect2()
	return rect

func _parse_point(source: Dictionary, bounds_px: Rect2, field: String, floor_id: String, file: String, errors: Array) -> Variant:
	var pos := _dict(source.get("position", null))
	var has_position := not pos.is_empty() and _has_number(pos, "x") and _has_number(pos, "y")
	var has_direct := _has_number(source, "x") and _has_number(source, "y")
	if not has_position and not has_direct:
		errors.append(_err("bad_type", "floors", floor_id, file, field, "Не указана позиция {position: {x, y}} или {x, y}", ""))
		return null
	var x := float(_num(pos.get("x", 0), 0.0)) if has_position else float(_num(source.get("x", 0), 0.0))
	var y := float(_num(pos.get("y", 0), 0.0)) if has_position else float(_num(source.get("y", 0), 0.0))
	if x < 0.0 or y < 0.0 or x > bounds_px.size.x or y > bounds_px.size.y:
		errors.append(_err("out_of_bounds", "floors", floor_id, file, field, "Позиция (%.0f, %.0f) вне границ комнаты %.0fx%.0f" % [x, y, bounds_px.size.x, bounds_px.size.y], ""))
		return null
	return Vector2(x, y)

func _text(source: Dictionary, key: String, fallback: String = "") -> String:
	if not source.has(key):
		return fallback
	var value: Variant = source[key]
	if typeof(value) == TYPE_STRING:
		return value
	return fallback

func _dict(value: Variant) -> Dictionary:
	if typeof(value) == TYPE_DICTIONARY:
		return value
	return {}

## Словарное поле с проверкой типа: отсутствует → {}; не объект → bad_type.
func _typed_object_field(source: Dictionary, key: String, field_path: String, floor_id: String, file: String, errors: Array, _entity_id: String) -> Dictionary:
	if not source.has(key) or source.get(key) == null:
		return {}
	if typeof(source.get(key)) != TYPE_DICTIONARY:
		errors.append(_err("bad_type", "floors", floor_id, file, field_path, "Поле должно быть объектом", ""))
		return {}
	return source.get(key) as Dictionary

## Массив непустых строк с проверкой типа: не массив → bad_type; элемент не строка/пустой → bad_value.
func _validated_string_array(source: Dictionary, key: String, field_path: String, floor_id: String, file: String, errors: Array) -> Array:
	var result: Array = []
	if not source.has(key) or source.get(key) == null:
		return result
	if typeof(source.get(key)) != TYPE_ARRAY:
		errors.append(_err("bad_type", "floors", floor_id, file, field_path, "Поле должно быть массивом строк", ""))
		return result
	var index := 0
	for raw_item in (source.get(key) as Array):
		if typeof(raw_item) != TYPE_STRING or String(raw_item).strip_edges().is_empty():
			errors.append(_err("bad_value", "floors", floor_id, file, "%s[%d]" % [field_path, index], "Ожидается непустая строка", ""))
			index += 1
			continue
		result.append(String(raw_item).strip_edges())
		index += 1
	return result

func _string_array(value: Variant) -> Array:
	var result: Array = []
	if typeof(value) == TYPE_ARRAY:
		for item in (value as Array):
			if typeof(item) == TYPE_STRING and not String(item).strip_edges().is_empty():
				result.append(String(item).strip_edges())
	return result

func _is_number_value(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT and is_finite(float(value)):
		return true
	return false

func _has_number(source: Dictionary, key: String) -> bool:
	if not source.has(key):
		return false
	var value: Variant = source[key]
	return typeof(value) == TYPE_INT or (typeof(value) == TYPE_FLOAT and is_finite(float(value)))

func _num(value: Variant, fallback: float) -> float:
	if typeof(value) == TYPE_INT:
		return float(value)
	if typeof(value) == TYPE_FLOAT and is_finite(float(value)):
		return float(value)
	return fallback

func _require_text(source: Dictionary, key: String, kind: String, id: String, file: String, errors: Array) -> void:
	if typeof(source.get(key, null)) != TYPE_STRING or String(source.get(key, "")).strip_edges().is_empty():
		errors.append(_err("missing_field", kind, id, file, key, "Отсутствует обязательное непустое поле '%s'" % key, ""))

func _check_schema(source: Dictionary, kind: String, id: String, file: String, errors: Array) -> void:
	if not source.has("schema_version"):
		errors.append(_err("missing_field", kind, id, file, "schema_version", "Отсутствует schema_version", "Укажите %d" % SUPPORTED_SCHEMA_VERSION))
		return
	var value: Variant = source["schema_version"]
	var is_int: bool = typeof(value) == TYPE_INT or (typeof(value) == TYPE_FLOAT and is_finite(float(value)) and float(value) == floor(float(value)))
	if not is_int:
		errors.append(_err("bad_type", kind, id, file, "schema_version", "schema_version должен быть целым числом", ""))
		return
	if int(value) != SUPPORTED_SCHEMA_VERSION:
		errors.append(_err("schema_version_unsupported", kind, id, file, "schema_version", "Неподдерживаемая schema_version %d" % int(value), "Поддерживается версия %d" % SUPPORTED_SCHEMA_VERSION))

func _safe_rel(value: String) -> bool:
	if value.is_empty() or value.length() > 256:
		return false
	if value.begins_with("/") or value.begins_with(".") or value.contains("..") or value.contains("\\") or value.contains(":") or value.contains("//"):
		return false
	for part in value.split("/", true):
		if part.is_empty() or part.begins_with(".") or part.ends_with("."):
			return false
	return true

func _is_slug(value: String) -> bool:
	if value.is_empty() or value.length() > 64:
		return false
	for index in range(value.length()):
		var code := value.unicode_at(index)
		var is_lower := code >= 97 and code <= 122
		var is_digit := code >= 48 and code <= 57
		if not is_lower and not is_digit and code != 95:
			return false
	return true

func _is_hex_color(value: String) -> bool:
	if value.length() != 7 or not value.begins_with("#"):
		return false
	for index in range(1, 7):
		var code := value.unicode_at(index)
		var is_digit := code >= 48 and code <= 57
		var is_lower := code >= 97 and code <= 102
		var is_upper := code >= 65 and code <= 70
		if not is_digit and not is_lower and not is_upper:
			return false
	return true

func _ref_id(ref: String) -> String:
	var trimmed := ref.strip_edges()
	if trimmed.is_empty():
		return ""
	var slash := trimmed.rfind("/")
	if slash < 0:
		return trimmed
	return trimmed.substr(slash + 1)

func _path_exists(path: String, check_files: bool) -> bool:
	if check_files:
		return FileAccess.file_exists(path)
	return true

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "code": "file_not_found", "message": "Файл не найден: %s" % path, "data": null}
	var size_probe := FileAccess.open(path, FileAccess.READ)
	if size_probe == null:
		return {"ok": false, "code": "file_not_found", "message": "Не удалось открыть файл %s (код %d)" % [path, FileAccess.get_open_error()], "data": null}
	var length := size_probe.get_length()
	size_probe.close()
	if length > MAX_JSON_FILE_BYTES:
		return {"ok": false, "code": "limit_exceeded", "message": "Файл слишком большой: %s (%d байт)" % [path, length], "data": null}
	var text := FileAccess.get_file_as_string(path)
	if text.strip_edges().is_empty():
		return {"ok": false, "code": "invalid_json", "message": "Файл пуст: %s" % path, "data": null}
	var parser := JSON.new()
	var parse_error := parser.parse(text)
	if parse_error != OK:
		return {"ok": false, "code": "invalid_json", "message": "Ошибка JSON в %s (строка %d): %s" % [path, parser.get_error_line(), parser.get_error_message()], "data": null}
	if typeof(parser.data) != TYPE_DICTIONARY:
		return {"ok": false, "code": "bad_type", "message": "Ожидается JSON-объект: %s" % path, "data": null}
	return {"ok": true, "code": "", "message": "", "data": parser.data}

func _png_size(path: String, errors: Array, kind: String, id: String, file: String) -> Vector2i:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() < 24:
		errors.append(_err("bad_asset", kind, id, file, "", "Файл слишком мал для PNG: %s" % file, ""))
		return Vector2i.ZERO
	var signature := [137, 80, 78, 71, 13, 10, 26, 10]
	for i in range(8):
		if int(bytes[i]) != int(signature[i]):
			errors.append(_err("bad_asset", kind, id, file, "", "Некорректная сигнатура PNG: %s" % file, "Перегенерируйте ассеты tools/build_world_assets.gd"))
			return Vector2i.ZERO
	# Полное декодирование (CRC/IHDR/IDAT) — битый PNG отклоняется до рантайма.
	var image := Image.new()
	if image.load_png_from_buffer(bytes) != OK or image.get_width() <= 0 or image.get_height() <= 0:
		errors.append(_err("bad_asset", kind, id, file, "", "PNG не декодируется (повреждён): %s" % file, "Перегенерируйте ассеты tools/build_world_assets.gd"))
		return Vector2i.ZERO
	return Vector2i(image.get_width(), image.get_height())

func _room_file(base_dir: String, floor_id: String, room_id: String) -> String:
	return base_dir.path_join("floors").path_join(floor_id).path_join("rooms").path_join(room_id + ".json")

func _err(code: String, kind: String, id: String, file: String, field: String, message: String, hint: String) -> Dictionary:
	return {"code": code, "kind": kind, "id": id, "file": file, "field": field, "message": message, "hint": hint}
