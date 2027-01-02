extends SceneTree
## Этап 2B: контент этажа 1 «Башня Завоевателей. Этаж 1 — Забытые руины» (floor_001):
## 6 основных комнат + тайник, объекты/сундуки/ловушки/головоломка/секрет/лор,
## встречи (EncounterRequest-совместимые), награды, окружение env_tower_floor_001,
## достижимость с учётом головоломки и негативные фикстуры.

const ContentRegistry = preload("res://scripts/infrastructure/content/content_registry.gd")
const FloorContentAdapter = preload("res://scripts/infrastructure/content/floor_content_adapter.gd")
const CreatureContentAdapter = preload("res://scripts/infrastructure/content/creature_content_adapter.gd")
const ExplorationService = preload("res://scripts/domain/exploration/exploration_service.gd")

const REAL_BASE := "res://content"
const TEST_BASE := "user://floor_001_content_tests/content"
const MAIN_ROOMS := ["room_entrance_hall", "room_ruined_corridors", "room_training_hall", "room_mechanical_bridge", "room_archive", "room_guardian_hall"]

var _passed := 0
var _failed := 0

func _init() -> void:
	_test_real_content()
	_test_validation()
	_test_reachability_and_puzzle()
	_test_rooms_and_spawns()
	_test_objects_and_rewards()
	_test_encounters()
	_test_environment_assets()
	_test_negative_fixtures()
	_cleanup()
	print("\nFloor 001 content tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _cleanup() -> void:
	_remove_dir_recursive(TEST_BASE.get_base_dir())

func _remove_dir_recursive(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while not entry.is_empty():
		var child := path.path_join(entry)
		if dir.current_is_dir():
			_remove_dir_recursive(child)
		else:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(child))
		entry = dir.get_next()
	dir.list_dir_end()

func _copy_tree(src: String, dst: String) -> bool:
	var dir := DirAccess.open(src)
	if dir == null:
		return false
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dst))
	var files := dir.get_files()
	for file_name in files:
		var from_path := src.path_join(String(file_name))
		var to_path := dst.path_join(String(file_name))
		var bytes := FileAccess.get_file_as_bytes(from_path)
		var out := FileAccess.open(to_path, FileAccess.WRITE)
		if out == null:
			return false
		out.store_buffer(bytes)
		out.close()
	var dirs := dir.get_directories()
	for dir_name in dirs:
		if not _copy_tree(src.path_join(String(dir_name)), dst.path_join(String(dir_name))):
			return false
	return true

func _real_ctx():
	var registry = ContentRegistry.new()
	var floor_adapter = FloorContentAdapter.new()
	floor_adapter.register(registry)
	var creature_adapter = CreatureContentAdapter.new()
	creature_adapter.register(registry)
	return {"registry": registry, "floor_adapter": floor_adapter, "creature_adapter": creature_adapter}

func _load_floor_model(ctx, floor_id: String = "floor_001") -> Dictionary:
	var result: Dictionary = ctx["floor_adapter"].load_floor(ctx["registry"], floor_id)
	return result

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

# --- Реальный контент ------------------------------------------------------------------

func _test_real_content() -> void:
	var ctx = _real_ctx()
	var registry = ctx["registry"]
	_check(registry.load_manifest(), "real: manifest loads")
	_check(registry.list_ids("floors") == PackedStringArray(["camp_foothold", "floor_001", "tutorial_floor"]), "real: floors index (N3a adds tutorial_floor)")
	var result: Dictionary = _load_floor_model(ctx)
	_check(bool(result.get("ok", false)), "real: floor_001 loads clean (%s)" % _codes(result.get("errors", [])))
	var model: Dictionary = result.get("model", {})
	_check(String(model.get("floor_id", "")) == "floor_001", "real: floor_id")
	_check(String(model.get("kind", "")) == "tower_floor" and String(model.get("type", "")) == "tower_floor", "real: kind/type tower_floor")
	_check(String(model.get("name", "")) == "Башня Завоевателей. Этаж 1 — Забытые руины", "real: name matches owner concept (%s)" % String(model.get("name", "")))
	_check(String(model.get("description", "")).contains("учебный комплекс"), "real: description mentions training complex")
	var difficulty: Dictionary = model.get("difficulty", {})
	_check(int(difficulty.get("tier", 0)) == 2, "real: difficulty tier 2")
	var level_hint: Array = difficulty.get("level_hint", [])
	_check(level_hint.size() == 2 and int(level_hint[0]) == 1 and int(level_hint[1]) == 5, "real: level_hint [1,5]")
	var links: Dictionary = model.get("links", {})
	_check(String(links.get("parent_ref", "")) == "floors/camp_foothold" and String(links.get("previous_ref", "")) == "floors/camp_foothold", "real: links parent/previous camp_foothold")
	_check(String(model.get("scene_path", "")) == "res://scenes/world/floor_001.tscn", "real: scene path")
	var env: Dictionary = model.get("environment", {})
	_check(String(env.get("id", "")) == "env_tower_floor_001", "real: environment ref resolved")
	_check(model.get("room_order", []) == ["room_entrance_hall", "room_ruined_corridors", "room_training_hall", "room_mechanical_bridge", "room_archive", "room_guardian_hall", "room_secret_vault"], "real: room order (6 main + secret vault)")
	var rooms: Dictionary = model.get("rooms", {})
	_check(rooms.size() == 7, "real: 7 rooms")
	for room_id in MAIN_ROOMS:
		_check(rooms.has(room_id), "real: main room %s present" % room_id)
	_check(rooms.has("room_secret_vault"), "real: secret vault room present")
	_check(String((rooms["room_secret_vault"] as Dictionary).get("kind", "")) == "secret", "real: secret vault kind secret")
	var entry: Dictionary = model.get("entry", {})
	_check(String(entry.get("room_id", "")) == "room_entrance_hall" and String(entry.get("spawn_id", "")) == "spawn_from_camp", "real: entry_point entrance hall / spawn_from_camp")
	_check(String((rooms["room_entrance_hall"] as Dictionary).get("title", "")) == "Входной зал", "real: entrance hall title")
	_check((model.get("encounters", {}) as Dictionary).size() == 3, "real: 3 encounters")
	_check((model.get("rewards", {}) as Dictionary).size() == 7, "real: 7 rewards")
	_check((model.get("objects", {}) as Dictionary).size() == 19, "real: 19 objects")
	# Лагерь: Врата ведут на этаж 1; ссылка links.exits обновлена.
	var camp_result: Dictionary = _load_floor_model(ctx, "camp_foothold")
	_check(bool(camp_result.get("ok", false)), "real: camp loads with floor_001 cross-links")
	var camp_links: Dictionary = (camp_result.get("model", {}) as Dictionary).get("links", {})
	var camp_exit_ok := false
	for raw_exit in (camp_links.get("exits", []) as Array):
		if String((raw_exit as Dictionary).get("to_floor_ref", "")) == "floors/floor_001":
			camp_exit_ok = true
	_check(camp_exit_ok, "real: camp links.exits points to floor_001")
	var camp_objects: Dictionary = (camp_result.get("model", {}) as Dictionary).get("objects", {})
	var gate_interaction: Dictionary = (camp_objects.get("object_gate", {}) as Dictionary).get("interaction", {})
	_check(String(gate_interaction.get("travel_to", "")) == "floors/floor_001", "real: camp gate travel_to floor_001")

func _test_validation() -> void:
	var ctx = _real_ctx()
	var registry = ctx["registry"]
	registry.load_manifest()
	var all_errors: Array = registry.validate_all()
	_check(all_errors.is_empty(), "validation: registry.validate_all clean (%s)" % _codes(all_errors))
	var world_errors: Array = ctx["floor_adapter"].validate_world(registry)
	_check(world_errors.is_empty(), "validation: validate_world clean (%s)" % _codes(world_errors))
	var creature_errors: Array = ctx["creature_adapter"].validate_creatures(registry)
	_check(creature_errors.is_empty(), "validation: validate_creatures clean (%s)" % _codes(creature_errors))

# --- Достижимость и головоломка --------------------------------------------------------

func _exit_reachability(model: Dictionary, room_ids: Array, start_room: String) -> Array:
	var reachable := {start_room: true}
	var changed := true
	while changed:
		changed = false
		for raw_room_id in room_ids:
			var room_id := String(raw_room_id)
			if not reachable.has(room_id):
				continue
			var room: Dictionary = model["rooms"][room_id]
			for raw_exit in (room.get("exits", []) as Array):
				var exit: Dictionary = raw_exit
				var target := String(exit.get("to_room_id", ""))
				if target.is_empty() or reachable.has(target):
					continue
				if (exit.get("requires_flags", []) as Array).is_empty():
					reachable[target] = true
					changed = true
	return reachable.keys()

func _closure_flags(model: Dictionary, room_ids: Array, start_room: String) -> Dictionary:
	# Симуляция исследований: комнаты достижимы через выходы с requires_flags;
	# объекты дают grants.flags и reward_ref→entries.flag при выполнении requires.
	var reachable := {start_room: true}
	var flags := {}
	var changed := true
	while changed:
		changed = false
		for raw_room_id in room_ids:
			var room_id := String(raw_room_id)
			if not reachable.has(room_id):
				continue
			var room: Dictionary = model["rooms"][room_id]
			for raw_object in (room.get("objects", []) as Array):
				var obj: Dictionary = raw_object
				var inter: Dictionary = obj.get("interaction", {})
				var required: Array = inter.get("requires_flags", [])
				var allowed := true
				for raw_flag in required:
					if not flags.has(String(raw_flag)):
						allowed = false
						break
				if not allowed:
					continue
				for raw_flag in (inter.get("grants_flags", []) as Array):
					if not flags.has(String(raw_flag)):
						flags[String(raw_flag)] = true
						changed = true
				var reward_ref := String(inter.get("reward_ref", ""))
				if not reward_ref.is_empty():
					var reward_id := reward_ref.get_file()
					var reward: Dictionary = model.get("rewards", {}).get(reward_id, {})
					for raw_entry in (reward.get("entries", []) as Array):
						if typeof(raw_entry) == TYPE_DICTIONARY and (raw_entry as Dictionary).has("flag"):
							var flag := String((raw_entry as Dictionary).get("flag", ""))
							if not flag.is_empty() and not flags.has(flag):
								flags[flag] = true
								changed = true
			for raw_exit in (room.get("exits", []) as Array):
				var exit: Dictionary = raw_exit
				var target := String(exit.get("to_room_id", ""))
				if target.is_empty() or reachable.has(target):
					continue
				var allowed_exit := true
				for raw_flag in (exit.get("requires_flags", []) as Array):
					if not flags.has(String(raw_flag)):
						allowed_exit = false
						break
				if allowed_exit:
					reachable[target] = true
					changed = true
	return {"rooms": reachable.keys(), "flags": flags.keys()}

func _test_reachability_and_puzzle() -> void:
	var ctx = _real_ctx()
	ctx["registry"].load_manifest()
	var model: Dictionary = _load_floor_model(ctx).get("model", {})
	var rooms: Dictionary = model.get("rooms", {})
	var all_room_ids := rooms.keys()
	# Без флагов и без взаимодействий (только выходы): Архив/Зал Хранителя/тайник недоступны.
	var closed_rooms := _exit_reachability(model, all_room_ids, "room_entrance_hall")
	closed_rooms.sort()
	_check(closed_rooms == ["room_entrance_hall", "room_mechanical_bridge", "room_ruined_corridors", "room_training_hall"], "puzzle: without flags only 4 rooms reachable (%s)" % str(closed_rooms))
	_check(not closed_rooms.has("room_archive") and not closed_rooms.has("room_guardian_hall") and not closed_rooms.has("room_secret_vault"), "puzzle: archive/guardian/secret closed before puzzle")
	# Выход в Архив требует флаг моста; выход в тайник — секретный проход.
	var bridge_exit: Dictionary = {}
	var corridor_exits: Array = (rooms["room_ruined_corridors"] as Dictionary).get("exits", [])
	for raw_exit in corridor_exits:
		if String((raw_exit as Dictionary).get("id", "")) == "exit_to_bridge":
			bridge_exit = raw_exit
	_check(not bridge_exit.is_empty() and String(bridge_exit.get("to_room_id", "")) == "room_mechanical_bridge", "puzzle: corridors -> bridge exit")
	var bridge_room: Dictionary = rooms["room_mechanical_bridge"]
	var archive_exit: Dictionary = {}
	for raw_exit in (bridge_room.get("exits", []) as Array):
		if String((raw_exit as Dictionary).get("id", "")) == "exit_to_archive":
			archive_exit = raw_exit
	_check(String(archive_exit.get("to_room_id", "")) == "room_archive", "puzzle: bridge exit leads to archive")
	_check((archive_exit.get("requires_flags", []) as Array) == ["bridge_extended"], "puzzle: archive exit requires bridge_extended")
	_check(not String(archive_exit.get("blocked_message", "")).is_empty(), "puzzle: blocked message present")
	var archive_secret_exit: Dictionary = {}
	for raw_exit in ((rooms["room_archive"] as Dictionary).get("exits", []) as Array):
		if String((raw_exit as Dictionary).get("id", "")) == "exit_to_secret":
			archive_secret_exit = raw_exit
	_check(String(archive_secret_exit.get("to_room_id", "")) == "room_secret_vault" and (archive_secret_exit.get("requires_flags", []) as Array) == ["secret_passage_open"], "secret: archive -> secret vault requires secret_passage_open")
	# С головоломкой: все 7 комнат достижимы (цепочка gear_alpha -> gear_beta -> secret_wall).
	var open := _closure_flags(model, all_room_ids, "room_entrance_hall")
	var open_rooms: Array = open["rooms"]
	open_rooms.sort()
	var expected_all := all_room_ids.duplicate()
	expected_all.sort()
	_check(open_rooms == expected_all, "puzzle: all 7 rooms reachable after puzzle (%s)" % str(open_rooms))
	_check((open["flags"] as Array).has("gear_alpha_on") and (open["flags"] as Array).has("bridge_extended") and (open["flags"] as Array).has("secret_passage_open"), "puzzle: closure obtains gear_alpha_on/bridge_extended/secret_passage_open")
	# Цепочка механизмов: gear_beta требует gear_alpha_on.
	var objects: Dictionary = model.get("objects", {})
	var gear_beta: Dictionary = objects.get("object_gear_beta", {})
	_check((gear_beta.get("interaction", {}).get("requires_flags", []) as Array) == ["gear_alpha_on"], "puzzle: gear beta requires gear_alpha_on")
	_check((gear_beta.get("interaction", {}).get("grants_flags", []) as Array).has("bridge_extended"), "puzzle: gear beta grants bridge_extended")
	var gear_alpha: Dictionary = objects.get("object_gear_alpha", {})
	_check((gear_alpha.get("interaction", {}).get("grants_flags", []) as Array) == ["gear_alpha_on"], "puzzle: gear alpha grants gear_alpha_on")
	var gear_hint_lines: Array = gear_alpha.get("interaction", {}).get("lines", [])
	_check(gear_hint_lines.size() >= 2 and String(gear_hint_lines[1]).contains("Большой"), "puzzle: alpha has hint about big mechanism")
	var hint_lines: Array = objects.get("object_bridge_hint", {}).get("interaction", {}).get("lines", [])
	_check(hint_lines.size() >= 1 and String(hint_lines[0]).contains("Учебном зале"), "puzzle: bridge hint explains order")
	# Выход в лагерь из Входного зала и вход в этаж 1 из лагеря (двунаправленно).
	var entrance_exit_camp: Dictionary = {}
	for raw_exit in ((rooms["room_entrance_hall"] as Dictionary).get("exits", []) as Array):
		if String((raw_exit as Dictionary).get("id", "")) == "exit_to_camp":
			entrance_exit_camp = raw_exit
	_check(String(entrance_exit_camp.get("to_floor_ref", "")) == "floors/camp_foothold", "link: entrance exit_to_camp -> camp_foothold")
	_check(String(entrance_exit_camp.get("to_spawn_id", "")) == "spawn_from_gate", "link: exit_to_camp arrives at camp spawn_from_gate")
	_check(String((objects.get("object_camp_remains", {}) as Dictionary).get("interaction", {}).get("grants_flags", [""])[0]) == "found_camp_remains", "link: camp remains grants flag")

func _test_rooms_and_spawns() -> void:
	var ctx = _real_ctx()
	ctx["registry"].load_manifest()
	var model: Dictionary = _load_floor_model(ctx).get("model", {})
	var service = ExplorationService.new()
	_check(service.configure(model), "domain: floor_001 configures")
	_check(service.current_room_id() == "room_entrance_hall" and service.position() == Vector2(240, 312), "domain: initial room/spawn")
	var rooms: Dictionary = model.get("rooms", {})
	for raw_room_id in rooms.keys():
		var room_id := String(raw_room_id)
		var room: Dictionary = rooms[room_id]
		var spawns: Dictionary = room.get("spawns", {})
		_check(not spawns.is_empty(), "room %s: has spawns" % room_id)
		var first_spawn_id := String(spawns.keys()[0])
		var entered: Dictionary = service.enter_room(room_id, first_spawn_id)
		_check(bool(entered.get("ok", false)) and service.current_room_id() == room_id, "room %s: domain enters" % room_id)
		_check(service.position() == spawns[first_spawn_id], "room %s: position equals spawn" % room_id)
		var bounds: Rect2 = room.get("bounds_px", Rect2())
		_check(bounds.size.x >= 640.0 * 0.4 and bounds.size.y >= 360.0 * 0.4, "room %s: reasonable size (%s)" % [room_id, str(bounds.size)])
	# Тайник скрыт: вход возможен только через exit_to_secret с флагом.
	var secret: Dictionary = rooms["room_secret_vault"]
	_check((secret.get("exits", []) as Array).size() == 1 and String((secret["exits"] as Array)[0].get("to_room_id", "")) == "room_archive", "secret: vault returns to archive")

# --- Объекты, сундуки, ловушки, лор ----------------------------------------------------

func _test_objects_and_rewards() -> void:
	var ctx = _real_ctx()
	ctx["registry"].load_manifest()
	var model: Dictionary = _load_floor_model(ctx).get("model", {})
	var objects: Dictionary = model.get("objects", {})
	var rewards: Dictionary = model.get("rewards", {})
	# Сундуки: 4, у каждого своя награда (одноразовость — first_time + ledger application).
	var chest_ids := ["object_chest_corridors", "object_chest_training", "object_chest_archive", "object_chest_secret_vault"]
	var reward_refs := {}
	var reward_kinds := {}
	for chest_id in chest_ids:
		var chest: Dictionary = objects.get(chest_id, {})
		_check(String(chest.get("type", "")) == "chest", "chest %s: type chest" % chest_id)
		var interaction: Dictionary = chest.get("interaction", {})
		var reward_ref := String(interaction.get("reward_ref", ""))
		_check(reward_ref.begins_with("floors/floor_001/rewards/"), "chest %s: reward_ref set (%s)" % [chest_id, reward_ref])
		reward_refs[reward_ref] = true
		var reward_id := reward_ref.get_file()
		_check(rewards.has(reward_id), "chest %s: reward %s defined" % [chest_id, reward_id])
		for raw_entry in (rewards.get(reward_id, {}) as Dictionary).get("entries", []) as Array:
			if typeof(raw_entry) == TYPE_DICTIONARY:
				for key in ["gold", "flag", "item"]:
					if (raw_entry as Dictionary).has(key):
						reward_kinds[key] = true
						if key == "item":
							reward_kinds["category:" + String(((raw_entry as Dictionary).get("item", {}) as Dictionary).get("category", ""))] = true
	_check(reward_refs.size() == 4, "chests: four distinct rewards")
	_check(reward_kinds.has("gold"), "rewards: gold present")
	_check(reward_kinds.has("category:crystal"), "rewards: blue crystal item present")
	_check(reward_kinds.has("category:book"), "rewards: book item present")
	_check(reward_kinds.has("category:equipment"), "rewards: equipment stub present")
	# Точка сохранения.
	var crystal: Dictionary = objects.get("object_save_crystal", {})
	_check(bool(crystal.get("interaction", {}).get("save_point", false)), "save crystal: interaction.save_point true")
	_check(String(crystal.get("sprite_key", "")) == "save_crystal", "save crystal: sprite key")
	# Ловушки: объекты обезвреживания + триггеры с skip_if_flags.
	for trap_id in ["object_trap_corridor", "object_trap_training"]:
		var trap: Dictionary = objects.get(trap_id, {})
		_check(String(trap.get("type", "")) == "trap", "trap %s: type trap" % trap_id)
		var disarm_flag := "trap_%s_disarmed" % ("corridor" if trap_id == "object_trap_corridor" else "training")
		_check((trap.get("interaction", {}).get("grants_flags", []) as Array).has(disarm_flag), "trap %s: grants %s" % [trap_id, disarm_flag])
		_check(not (trap.get("interaction", {}).get("lines", []) as Array).is_empty(), "trap %s: disarm lines" % trap_id)
	var rooms: Dictionary = model.get("rooms", {})
	var trap_triggers := {}
	for raw_room in ["room_ruined_corridors", "room_training_hall"]:
		for raw_trigger in ((rooms[raw_room] as Dictionary).get("triggers", []) as Array):
			var trigger: Dictionary = raw_trigger
			if String(trigger.get("kind", "")) == "trap":
				trap_triggers[String(trigger.get("id", ""))] = trigger
	_check(trap_triggers.size() == 2, "traps: two trap triggers (%s)" % str(trap_triggers.keys()))
	_check((trap_triggers.get("trigger_trap_corridor", {}) as Dictionary).get("skip_if_flags", []) == ["trap_corridor_disarmed"], "traps: corridor trigger skipped when disarmed")
	_check((trap_triggers.get("trigger_trap_training", {}) as Dictionary).get("skip_if_flags", []) == ["trap_training_disarmed"], "traps: training trigger skipped when disarmed")
	_check(not String((trap_triggers.get("trigger_trap_corridor", {}) as Dictionary).get("message", "")).is_empty(), "traps: corridor message present")
	# Секрет: потайная стена открывает проход.
	var secret_wall: Dictionary = objects.get("object_secret_wall", {})
	_check((secret_wall.get("interaction", {}).get("grants_flags", []) as Array).has("secret_passage_open"), "secret wall: grants secret_passage_open")
	_check((secret_wall.get("interaction", {}).get("lines", []) as Array).size() >= 1, "secret wall: lines")
	# Лор: 4 записи Архива + следы лагеря + надписи.
	var notes := ["object_archive_note_1", "object_archive_note_2", "object_archive_note_3", "object_archive_note_4"]
	var seen_texts := {}
	for note_id in notes:
		var note: Dictionary = objects.get(note_id, {})
		_check(String(note.get("type", "")) == "note", "lore %s: type note" % note_id)
		var note_lines: Array = note.get("interaction", {}).get("lines", [])
		_check(note_lines.size() >= 1 and not String(note_lines[0]).strip_edges().is_empty(), "lore %s: text present" % note_id)
		var text := String(note_lines[0]) if not note_lines.is_empty() else ""
		_check(not seen_texts.has(text), "lore %s: unique text" % note_id)
		seen_texts[text] = true
		_check((note.get("interaction", {}).get("grants_flags", []) as Array).has("read_archive_note_%s" % note_id.substr(note_id.length() - 1)), "lore %s: read flag" % note_id)
	_check(seen_texts.size() == 4, "lore: 4 unique archive records")
	var combined_lore := ""
	for raw_text in seen_texts.keys():
		combined_lore += String(raw_text)
	_check(combined_lore.contains("покорител") and combined_lore.contains("Хранитель") and combined_lore.contains("автомат"), "lore: covers pioneers/keepers/automata")
	# Закрытая дверь и печать завершения этажа.
	var closed_door: Dictionary = objects.get("object_closed_door", {})
	_check((closed_door.get("interaction", {}).get("requires_flags", []) as Array) == ["bridge_extended"], "door: requires bridge_extended")
	var seal: Dictionary = objects.get("object_guardian_seal", {})
	_check((seal.get("interaction", {}).get("requires_flags", []) as Array) == ["guardian_defeated"], "seal: requires guardian_defeated")
	_check((seal.get("interaction", {}).get("grants_flags", []) as Array).has("floor_001_completed"), "seal: grants floor_001_completed")
	_check(String(seal.get("interaction", {}).get("reward_ref", "")) == "floors/floor_001/rewards/reward_floor_clear", "seal: reward_floor_clear")

func _test_encounters() -> void:
	var ctx = _real_ctx()
	ctx["registry"].load_manifest()
	var model: Dictionary = _load_floor_model(ctx).get("model", {})
	var encounters: Dictionary = model.get("encounters", {})
	_check(encounters.keys().size() == 3, "encounters: 3 loaded")
	var rooms: Dictionary = model.get("rooms", {})
	var trigger_refs := {}
	for raw_room_id in rooms.keys():
		for raw_trigger in ((rooms[raw_room_id] as Dictionary).get("triggers", []) as Array):
			var trigger: Dictionary = raw_trigger
			if String(trigger.get("kind", "")) == "encounter":
				trigger_refs[String(trigger.get("ref", ""))] = String(raw_room_id)
	_check(trigger_refs.size() == 3, "encounters: 3 trigger zones (%s)" % str(trigger_refs.keys()))
	var creatures: Dictionary = {}
	for creature_id in ["ruin_sentinel", "training_automaton", "ruin_keeper"]:
		var creature_result: Dictionary = ctx["creature_adapter"].load_creature(ctx["registry"], creature_id)
		creatures[creature_id] = creature_result.get("model", {})
	for raw_encounter_id in encounters.keys():
		var encounter_id := String(raw_encounter_id)
		var encounter: Dictionary = encounters[encounter_id]
		var encounter_ref := "floors/floor_001/encounters/%s" % encounter_id
		_check(trigger_refs.has(encounter_ref), "encounter %s: has trigger zone in room" % encounter_id)
		_check(int(encounter.get("level", 0)) >= 1, "encounter %s: level set" % encounter_id)
		_check(not String(encounter.get("title", "")).is_empty(), "encounter %s: title" % encounter_id)
		_check(not String(encounter.get("seed_salt", "")).is_empty(), "encounter %s: seed_salt" % encounter_id)
		var waves: Array = encounter.get("waves", [])
		_check(waves.size() >= 1, "encounter %s: waves" % encounter_id)
		for raw_wave in waves:
			for raw_entry in ((raw_wave as Dictionary).get("entries", []) as Array):
				var entry: Dictionary = raw_entry
				var creature_ref := String(entry.get("creature_ref", ""))
				_check(creature_ref.begins_with("creatures/"), "encounter %s: creature_ref format" % encounter_id)
				var creature_id := creature_ref.get_file()
				_check(creatures.has(creature_id), "encounter %s: creature %s exists" % [encounter_id, creature_id])
				var variant_id := String(entry.get("variant", ""))
				if not variant_id.is_empty():
					var variant_found := false
					for raw_variant in (creatures.get(creature_id, {}) as Dictionary).get("variants", []) as Array:
						if String((raw_variant as Dictionary).get("id", "")) == variant_id:
							variant_found = true
					_check(variant_found, "encounter %s: variant %s exists in %s" % [encounter_id, variant_id, creature_id])
				_check(int(entry.get("count", 1)) >= 1, "encounter %s: count positive" % encounter_id)
	var keeper: Dictionary = encounters.get("encounter_ruin_keeper", {})
	_check(String(keeper.get("title", "")) == "Хранитель руин", "encounter keeper: title")
	var keeper_victory: Dictionary = keeper.get("on_victory", {})
	_check((keeper_victory.get("flags", []) as Array).has("guardian_defeated"), "encounter keeper: on_victory flags guardian_defeated")
	_check(String(keeper_victory.get("reward_ref", "")) == "floors/floor_001/rewards/reward_guardian", "encounter keeper: reward_guardian")
	_check(bool(keeper_victory.get("floor_cleared", false)), "encounter keeper: floor_cleared true")
	_check(trigger_refs.get("floors/floor_001/encounters/encounter_patrol_corridors", "") == "room_ruined_corridors", "encounter patrol: in corridors")
	var training: Dictionary = encounters.get("encounter_training_hall", {})
	_check(trigger_refs.get("floors/floor_001/encounters/encounter_training_hall", "") == "room_training_hall", "encounter training: in training hall")
	_check(String(((training.get("waves", []) as Array)[0] as Dictionary).get("entries", [])[0].get("variant", "")) == "stone_guard", "encounter training: uses stone_guard variant")

func _test_environment_assets() -> void:
	var ctx = _real_ctx()
	ctx["registry"].load_manifest()
	var env_result: Dictionary = ctx["floor_adapter"].load_environment(ctx["registry"], "env_tower_floor_001")
	_check(bool(env_result.get("ok", false)), "env: loads clean (%s)" % _codes(env_result.get("errors", [])))
	var env: Dictionary = env_result.get("model", {})
	_check(int(env.get("tile_size", 0)) == 16, "env: tile_size 16")
	_check(int(env.get("columns", 0)) == 8 and int(env.get("rows", 0)) == 4, "env: 8x4 atlas")
	_check(env.get("sheet_size", Vector2i.ZERO) == Vector2i(128, 64), "env: sheet 128x64")
	_check((env.get("tiles", {}) as Dictionary).size() == 32, "env: 32 tiles")
	for tile_id in ["floor_stone", "wall_stone", "water", "waterfall", "bridge_wood", "floor_gold", "floor_rune", "carpet_red", "stairs"]:
		_check((env.get("tiles", {}) as Dictionary).has(tile_id), "env: tile %s present" % tile_id)
	var sprites: Dictionary = env.get("sprites", {})
	_check(sprites.size() == 21, "env: 21 sprites (%d)" % sprites.size())
	for sprite_key in ["arch", "banner", "torch", "star_circle", "waterfall", "gear_mechanism", "lever", "closed_door", "chest", "save_crystal", "blue_crystal", "spike_trap", "secret_wall", "guardian_seal", "statue_keeper", "archive_shelf", "training_dummy", "camp_remains", "note_scroll", "rubble", "pillar"]:
		_check(sprites.has(sprite_key), "env: sprite %s declared" % sprite_key)
		if sprites.has(sprite_key):
			var path := String(sprites[sprite_key])
			_check(FileAccess.file_exists(path), "env: sprite file exists %s" % sprite_key)
			var image := Image.new()
			_check(image.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) == OK, "env: sprite decodes %s" % sprite_key)
			if image.get_width() > 0:
				_check(image.get_width() % 8 == 0 and image.get_height() % 8 == 0, "env: sprite %s multiple of 8" % sprite_key)
				_check(image.get_width() >= 8 and image.get_height() >= 8 and image.get_width() <= 256 and image.get_height() <= 256, "env: sprite %s size sane" % sprite_key)
				_check(image.detect_alpha() != Image.ALPHA_NONE, "env: sprite %s has alpha" % sprite_key)
	_check((env.get("palette", []) as Array).size() >= 40, "env: palette documented (%d)" % (env.get("palette", []) as Array).size())
	var sheet_bytes := FileAccess.get_file_as_bytes(String(env.get("sheet_path", "")))
	var sheet := Image.new()
	_check(sheet.load_png_from_buffer(sheet_bytes) == OK and sheet.get_width() == 128 and sheet.get_height() == 64, "env: tileset PNG 128x64")
	var colors := {}
	for y in range(sheet.get_height()):
		for x in range(sheet.get_width()):
			colors[sheet.get_pixel(x, y).to_html(false)] = true
	_check(colors.size() >= 25, "env: tileset rich palette (%d colours)" % colors.size())

# --- Негативные фикстуры (копия реального контента) --------------------------------------

func _write_fixture_copy() -> String:
	_remove_dir_recursive(TEST_BASE)
	for sub_dir in ["environments", "creatures", "floors"]:
		if not _copy_tree(REAL_BASE.path_join(sub_dir), TEST_BASE.path_join(sub_dir)):
			return ""
	var manifest_bytes := FileAccess.get_file_as_bytes(REAL_BASE.path_join("manifest.json"))
	var out := FileAccess.open(TEST_BASE.path_join("manifest.json"), FileAccess.WRITE)
	out.store_buffer(manifest_bytes)
	out.close()
	return TEST_BASE

func _errors_for_copy(base: String) -> Array:
	var registry = ContentRegistry.new()
	registry.configure(base, {})
	var adapter = FloorContentAdapter.new()
	adapter.register(registry)
	var creature_adapter = CreatureContentAdapter.new()
	creature_adapter.register(registry)
	registry.load_manifest()
	var result: Dictionary = adapter.load_floor(registry, "floor_001")
	return result.get("errors", [])

func _set_nested(data: Variant, key_path: Array, value: Variant) -> void:
	var current: Variant = data
	for index in range(key_path.size() - 1):
		var key: Variant = key_path[index]
		if typeof(key) == TYPE_INT:
			current = (current as Array)[int(key)]
		else:
			current = (current as Dictionary)[String(key)]
	var last: Variant = key_path[key_path.size() - 1]
	if typeof(last) == TYPE_INT:
		(current as Array)[int(last)] = value
	else:
		(current as Dictionary)[String(last)] = value

func _expect_json_set(label: String, rel_path: String, key_path: Array, value: Variant, expected_code: String) -> void:
	var base := _write_fixture_copy()
	if base.is_empty():
		_check(false, "negative %s: fixture copy failed" % label)
		return
	var full_path := base.path_join(rel_path)
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(full_path))
	var data: Dictionary = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	_set_nested(data, key_path, value)
	var file := FileAccess.open(full_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data, "  "))
	file.close()
	var errors := _errors_for_copy(base)
	_check(_has_code(errors, expected_code), "negative: %s -> %s (got %s)" % [label, expected_code, _codes(errors)])

func _expect_file_removed(label: String, rel_path: String, expected_code: String) -> void:
	var base := _write_fixture_copy()
	if base.is_empty():
		_check(false, "negative %s: fixture copy failed" % label)
		return
	DirAccess.remove_absolute(ProjectSettings.globalize_path(base.path_join(rel_path)))
	var errors := _errors_for_copy(base)
	_check(_has_code(errors, expected_code), "negative: %s -> %s (got %s)" % [label, expected_code, _codes(errors)])

func _test_negative_fixtures() -> void:
	# Базовая копия валидна.
	var clean_base := _write_fixture_copy()
	_check(not clean_base.is_empty() and _errors_for_copy(clean_base).is_empty(), "copy: real content copy validates clean")
	var encounter_path := "floors/floor_001/encounters/encounter_patrol_corridors.json"
	_expect_json_set("encounter unknown creature", encounter_path, ["waves", 0, "entries", 0, "creature_ref"], "creatures/ghost", "unknown_ref")
	_expect_json_set("encounter bad variant", encounter_path, ["waves", 0, "entries", 0, "variant"], "ghost_variant", "unknown_ref")
	_expect_json_set("encounter bad count", encounter_path, ["waves", 0, "entries", 0, "count"], 99, "bad_value")
	_expect_json_set("encounter bad entry level", encounter_path, ["waves", 0, "entries", 0, "level"], 0, "bad_value")
	_expect_json_set("encounter bad level", encounter_path, ["level"], 999, "bad_value")
	_expect_json_set("encounter on_victory missing reward", encounter_path, ["on_victory", "reward_ref"], "floors/floor_001/rewards/ghost_reward", "file_not_found")
	_expect_json_set("encounter on_victory unknown field", encounter_path, ["on_victory", "gold"], 10, "unsupported_field")
	_expect_json_set("reward unsupported entry", "floors/floor_001/rewards/reward_corridors_chest.json", ["entries", 0], {"experience": 10}, "unsupported_field")
	_expect_json_set("reward negative gold", "floors/floor_001/rewards/reward_corridors_chest.json", ["entries", 0, "gold"], -5, "bad_value")
	_expect_json_set("reward bad item category", "floors/floor_001/rewards/reward_training_chest.json", ["entries", 0, "item", "category"], "weapon", "bad_value")
	_expect_json_set("reward empty entries", "floors/floor_001/rewards/reward_corridors_chest.json", ["entries"], [], "missing_field")
	_expect_json_set("reward item missing name", "floors/floor_001/rewards/reward_archive_chest.json", ["entries", 0, "item", "name"], "", "bad_value")
	_expect_json_set("reward bad flag", "floors/floor_001/rewards/reward_bridge_puzzle.json", ["entries", 1, "flag"], "Bad Flag", "bad_value")
	_expect_json_set("interaction reward_ref missing", "floors/floor_001/objects/object_chest_corridors.json", ["interaction", "grants", "reward_ref"], "floors/floor_001/rewards/ghost", "file_not_found")
	_expect_json_set("interaction travel_to unknown floor", "floors/floor_001/objects/object_camp_remains.json", ["interaction", "travel_to"], "floors/floor_999", "file_not_found")
	_expect_json_set("interaction save_point string", "floors/floor_001/objects/object_save_crystal.json", ["interaction", "save_point"], "yes", "bad_type")
	_expect_json_set("trigger unknown kind", "floors/floor_001/rooms/room_ruined_corridors.json", ["triggers", 1, "kind"], "portal", "bad_type")
	_expect_json_set("trigger trap missing object", "floors/floor_001/rooms/room_ruined_corridors.json", ["triggers", 1, "ref"], "floors/floor_001/objects/object_ghost", "file_not_found")
	_expect_json_set("trigger message number", "floors/floor_001/rooms/room_training_hall.json", ["triggers", 1, "message"], 42, "bad_type")
	_expect_json_set("difficulty level_hint reversed", "floors/floor_001/floor.json", ["difficulty", "level_hint"], [5, 1], "bad_value")
	_expect_json_set("difficulty unknown field", "floors/floor_001/floor.json", ["difficulty", "tier_label"], "hard", "unsupported_field")
	_expect_json_set("links parent unknown", "floors/floor_001/floor.json", ["links", "parent_ref"], "floors/ghost", "unknown_ref")
	_expect_file_removed("env missing tileset png", "environments/env_tower_floor_001/tileset.png", "file_not_found")
	_expect_file_removed("env missing sprite png", "environments/env_tower_floor_001/sprites/note_scroll.png", "file_not_found")
	_expect_json_set("env tile out of grid", "environments/env_tower_floor_001.json", ["tileset", "tiles", "ghost_tile"], {"col": 9, "row": 0}, "out_of_bounds")
	# Этап 2B (аудит): членство ссылок в списках/индексах и строгие типы триггеров/выходов.
	_expect_json_set("interaction reward_ref not listed in floor.rewards", "floors/floor_001/floor.json", ["rewards"], [], "unknown_ref")
	_expect_json_set("encounter creature file exists but not indexed", "creatures/index.json", ["entries"], [
		{"id": "ruin_keeper", "path": "creatures/ruin_keeper/creature.json"},
		{"id": "training_automaton", "path": "creatures/training_automaton/creature.json"},
	], "unknown_ref")
	_expect_json_set("cross-floor exit to_spawn_id unknown", "floors/floor_001/rooms/room_entrance_hall.json", ["exits", 1, "to_spawn_id"], "ghost_spawn", "unknown_spawn")
	_expect_json_set("trigger once non-bool", "floors/floor_001/rooms/room_ruined_corridors.json", ["triggers", 1, "once"], "yes", "bad_type")
	_expect_json_set("trigger duplicate id", "floors/floor_001/rooms/room_ruined_corridors.json", ["triggers", 1, "id"], "trigger_patrol_corridors", "duplicate_id")
	_expect_json_set("trap trigger ref to non-trap object", "floors/floor_001/rooms/room_ruined_corridors.json", ["triggers", 1, "ref"], "floors/floor_001/objects/object_chest_corridors", "bad_ref")
	_expect_json_set("exit duplicate id", "floors/floor_001/rooms/room_ruined_corridors.json", ["exits", 1, "id"], "exit_to_entrance", "duplicate_id")
