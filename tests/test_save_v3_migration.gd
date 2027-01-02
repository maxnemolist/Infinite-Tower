extends SceneTree
## Этап 3 (Save v3): миграция 2→3 без потерь, цепочка 0→1→2→3, идемпотентность,
## v3 roundtrip, негативы типов/лимитов/whitelist, будущая версия >3 не
## перезаписывается (архив + сообщение), битый JSON/бэкап/rollback.

const SaveMigrations = preload("res://scripts/infrastructure/save_migrations.gd")
const SaveManager = preload("res://scripts/core/save_manager.gd")
const SaveRepository = preload("res://scripts/infrastructure/save_repository.gd")
const SeedPolicy = preload("res://scripts/infrastructure/seed_policy.gd")

const TEST_DIR := "user://save_v3_migration_tests"
const TEST_PATH := "user://save_v3_migration_tests/save.json"
const REFERENCE_PATH := "res://tests/fixtures/save/v2_state_reference.json"

var _passed := 0
var _failed := 0
var _migrations = SaveMigrations.new()

func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	_cleanup()
	_run_tests()
	_cleanup()
	print("\nSave v3 migration tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_v2_reference_migrates_without_loss()
	_test_v2_file_load_migrate_save_roundtrip()
	_test_zero_to_three_chain_and_idempotency()
	_test_v3_roundtrip_full()
	_test_negative_v3_validation()
	_test_raw_v3_structure_and_whitelist()
	_test_future_version_not_overwritten()
	_test_corrupt_and_backup_rollback()
	_test_boundary_limits_v3()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _cleanup() -> void:
	var dir := DirAccess.open(TEST_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + String(file_name)))

func _canonical(value: Variant) -> String:
	if typeof(value) == TYPE_DICTIONARY:
		var keys: Array = (value as Dictionary).keys()
		keys.sort_custom(func(a, b): return String(a) < String(b))
		var parts: Array[String] = []
		for key in keys:
			parts.append(JSON.stringify(String(key)) + ":" + _canonical((value as Dictionary)[key]))
		return "{" + ",".join(parts) + "}"
	if typeof(value) == TYPE_ARRAY:
		var parts: Array[String] = []
		for item in (value as Array):
			parts.append(_canonical(item))
		return "[" + ",".join(parts) + "]"
	if typeof(value) == TYPE_INT:
		return str(int(value))
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		if is_finite(number) and number == floor(number) and absf(number) <= 9007199254740992.0:
			return str(int(number))
		return str(number)
	if typeof(value) == TYPE_BOOL:
		return "true" if bool(value) else "false"
	if typeof(value) == TYPE_STRING:
		return JSON.stringify(String(value))
	return str(value)

func _write_raw(text: String) -> bool:
	var file := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	if file == null:
		push_error("unable to write %s" % TEST_PATH)
		return false
	file.store_string(text)
	file.close()
	return true

func _make_hero() -> Dictionary:
	return {
		"id": "h001", "name": "Рейн", "class": "Воин", "level": 1,
		"hp": 145, "max_hp": 145, "attack": 22, "defense": 8, "alive": true, "xp": 0
	}

func _valid_state() -> Dictionary:
	return {
		"heroes": [_make_hero()],
		"floor": 2,
		"gold": 150,
		"guild_time": 1,
		"starter_seed": 424242,
		"solo_start": false,
		"content_version": "0.5.0",
		"world_seed": 20260101,
		"exploration": {
			"location_ref": "floors/floor_001",
			"room_ref": "floors/floor_001/rooms/room_ruined_corridors",
			"position": {"x": 272.0, "y": 150.0},
			"facing": "up",
			"leader_hero_id": "h001",
			"visited_locations": ["floors/camp_foothold", "floors/floor_001"],
			"rooms": {"floors/floor_001/rooms/room_ruined_corridors": {"visited": true, "cleared": false}},
			"objects": {"floors/floor_001/objects/object_chest_corridors": {"state": "used", "interactions": 1, "consumed": true}},
			"encounters_done": ["floors/floor_001/encounters/encounter_patrol_corridors"],
			"flags": {"gear_alpha_on": true},
			"discovered": {"floors/floor_001/rooms/room_ruined_corridors": true},
			"triggers": {"floors/floor_001/triggers/trigger_trap_training": true},
			"encounters": {"floors/floor_001/encounters/encounter_training_hall": {"triggered": true, "cleared": false, "trigger_ref": "trigger_training_encounter"}},
			"reward_claims": {"floors/floor_001/rewards/reward_corridors_chest": true},
			"world_items": {"blue_crystal": {"id": "blue_crystal", "name": "Синий кристалл", "category": "crystal", "quantity": 1}}
		},
		"narrative": {"flags": {"prologue_done": true}, "seen": ["scene_intro"], "codex": ["codex_tower"], "arc": "prologue", "hero_beats": {"h001": ["intro_done"]}},
		"npcs": {"floors/camp_foothold/npcs/npc_gatekeeper": {"met": true, "talk_count": 2}},
		"presentation": {"visual_costumes": {"h001": "default"}, "locale": "ru", "settings": {"audio_master": 0.75, "fullscreen": false}}
	}

func _dup_state() -> Dictionary:
	return _valid_state().duplicate(true)

# --- 1) v2 reference: миграция без потерь ---------------------------------------------

func _test_v2_reference_migrates_without_loss() -> void:
	var reference: Variant = JSON.parse_string(FileAccess.get_file_as_string(REFERENCE_PATH))
	_check(typeof(reference) == TYPE_DICTIONARY, "v2 ref: fixture parsed")
	if typeof(reference) != TYPE_DICTIONARY:
		return
	var v2_raw: Dictionary = (reference as Dictionary).duplicate(true)
	v2_raw["version"] = 1
	v2_raw["schema_version"] = 2
	var legacy_keys := ["heroes", "reserve", "gacha", "missions", "hub", "residents", "civilian", "floor", "gold", "guild_time", "starter_seed", "solo_start"]
	var before := {}
	for key in legacy_keys:
		before[key] = v2_raw.get(key)
	var result: Dictionary = _migrations.migrate(v2_raw)
	_check(bool(result["ok"]) and (result["steps"] as Array) == ["2->3"], "v2 ref: migrate 2->3 ok")
	_check(int(result["schema_version"]) == 3 and int(result["migrated_from"]) == 2, "v2 ref: schema 3 from 2")
	var root: Dictionary = result["root"]
	for key in legacy_keys:
		_check(_canonical(root.get(key)) == _canonical(before[key]), "v2 ref: field %s preserved" % key)
	_check(root.has("content_version") and root.has("world_seed") and root.has("exploration") and root.has("narrative") and root.has("npcs") and root.has("presentation"), "v2 ref: v3 sections added")
	_check(String(root.get("content_version", "")) == SaveMigrations.DEFAULT_CONTENT_VERSION, "v2 ref: content_version default")
	_check(int(root.get("world_seed", 0)) == SeedPolicy.world_seed_from_starter(int(v2_raw.get("starter_seed", 0))), "v2 ref: world_seed derived from starter_seed")
	_check(_canonical(root.get("exploration", {})) == _canonical(SaveMigrations.default_exploration_state()), "v2 ref: exploration defaults")
	_check(_canonical(root.get("narrative", {})) == _canonical(SaveMigrations.default_narrative_state()), "v2 ref: narrative defaults")
	_check((root.get("npcs", {"x": 1}) as Dictionary).is_empty(), "v2 ref: npcs default empty")
	_check(_canonical(root.get("presentation", {})) == _canonical(SaveMigrations.default_presentation_state()), "v2 ref: presentation defaults")
	_check(int(v2_raw.get("schema_version", 0)) == 2 and not v2_raw.has("exploration"), "v2 ref: input not mutated")
	# v2-файл, где v3-секции уже присутствуют: миграция сохраняет их значения (не перетирает).
	var v2_with_v3 := v2_raw.duplicate(true)
	v2_with_v3["content_version"] = "0.4.0"
	v2_with_v3["world_seed"] = 12345
	v2_with_v3["exploration"] = {"location_ref": "floors/floor_001", "flags": {"gear_alpha_on": true}}
	v2_with_v3["narrative"] = {"arc": "prologue"}
	v2_with_v3["npcs"] = {"floors/camp_foothold/npcs/npc_gatekeeper": {"met": true, "talk_count": 3}}
	v2_with_v3["presentation"] = {"locale": "en"}
	var kept: Dictionary = _migrations.migrate(v2_with_v3)
	_check(bool(kept["ok"]) and String(kept["root"].get("content_version", "")) == "0.4.0", "v2 existing v3 content_version preserved")
	_check(int(kept["root"].get("world_seed", 0)) == 12345, "v2 existing v3 world_seed preserved")
	_check(_canonical(kept["root"].get("exploration", {})) == _canonical(v2_with_v3["exploration"]), "v2 existing v3 exploration preserved")
	_check(_canonical(kept["root"].get("narrative", {})) == _canonical(v2_with_v3["narrative"]), "v2 existing v3 narrative preserved")
	_check(_canonical(kept["root"].get("npcs", {})) == _canonical(v2_with_v3["npcs"]), "v2 existing v3 npcs preserved")
	_check(_canonical(kept["root"].get("presentation", {})) == _canonical(v2_with_v3["presentation"]), "v2 existing v3 presentation preserved")

# --- 2) v2-файл: load → (migrate) → save → load: прежние данные идентичны ----------------

func _test_v2_file_load_migrate_save_roundtrip() -> void:
	_cleanup()
	var reference: Variant = JSON.parse_string(FileAccess.get_file_as_string(REFERENCE_PATH))
	if typeof(reference) != TYPE_DICTIONARY:
		_check(false, "v2 roundtrip: fixture parsed")
		return
	var v2_raw: Dictionary = (reference as Dictionary).duplicate(true)
	v2_raw["version"] = 1
	v2_raw["schema_version"] = 2
	v2_raw["starter_seed"] = 424242
	if not _write_raw(JSON.stringify(v2_raw)):
		_check(false, "v2 roundtrip: raw written")
		return
	var manager = SaveManager.new(TEST_PATH)
	var first_loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManager.LOAD_OK, "v2 roundtrip: v2 file loads via migration")
	_check(int(first_loaded.get("schema_version", 0)) == 3, "v2 roundtrip: loaded as schema 3")
	_check(int(first_loaded.get("floor", 0)) == 3 and int(first_loaded.get("gold", 0)) == 250 and int(first_loaded.get("guild_time", 0)) == 2, "v2 roundtrip: scalars preserved")
	# Этап N2: лимит отряда 4 — 5-й герой v2-сейва переносится в резерв без потери.
	_check((first_loaded.get("heroes", []) as Array).size() == 4 and (first_loaded.get("reserve", []) as Array).size() == 1 and String(((first_loaded.get("heroes", []) as Array)[0] as Dictionary).get("name", "")) == "Рейн", "v2 roundtrip: heroes preserved (4 party + 1 reserve)")
	_check(((first_loaded.get("heroes", []) as Array)[0] as Dictionary).has("rpg") and ((first_loaded.get("heroes", []) as Array)[0] as Dictionary).has("life"), "v2 roundtrip: hero rpg/life preserved")
	_check((first_loaded.get("residents", []) as Array).size() == 1 and (first_loaded.get("gacha", {}) as Dictionary).get("duplicates", {}).has("h001"), "v2 roundtrip: residents/gacha preserved")
	_check((first_loaded.get("missions", {}) as Dictionary).get("claimed", {}).has("mission_first_victory") and (first_loaded.get("hub", {}) as Dictionary).get("visited", {}).has("hub_tavern"), "v2 roundtrip: missions/hub preserved")
	_check(int(first_loaded.get("world_seed", 0)) == SeedPolicy.world_seed_from_starter(424242), "v2 roundtrip: world_seed derived")
	_check(String(first_loaded.get("exploration", {}).get("location_ref", "")) == "floors/camp_foothold", "v2 roundtrip: exploration default camp")
	_check(manager.save_game(first_loaded), "v2 roundtrip: migrated save written")
	var saved_raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(TEST_PATH))
	_check(typeof(saved_raw) == TYPE_DICTIONARY and int((saved_raw as Dictionary).get("schema_version", 0)) == 3, "v2 roundtrip: file now schema 3")
	_check(String(((saved_raw as Dictionary).get("content_version", ""))) == SaveMigrations.DEFAULT_CONTENT_VERSION, "v2 roundtrip: migrated content_version kept until next session save")
	var second_manager = SaveManager.new(TEST_PATH)
	var second_loaded: Dictionary = second_manager.load_game()
	_check(second_manager.last_load_status == SaveManager.LOAD_OK, "v2 roundtrip: reload v3 OK")
	var core_keys := ["heroes", "reserve", "gacha", "missions", "hub", "residents", "civilian", "floor", "gold", "guild_time", "starter_seed", "solo_start"]
	for key in core_keys:
		_check(_canonical(second_loaded.get(key)) == _canonical(first_loaded.get(key)), "v2 roundtrip: pre-v3 data identical (%s)" % key)
	_check(int(second_loaded.get("world_seed", 0)) == int(first_loaded.get("world_seed", 0)), "v2 roundtrip: world_seed identical")
	_check(_canonical(second_loaded.get("exploration", {})) == _canonical(first_loaded.get("exploration", {})), "v2 roundtrip: exploration defaults identical")
	_cleanup()

# --- 3) 0→1→2→3 и идемпотентность ------------------------------------------------------

func _test_zero_to_three_chain_and_idempotency() -> void:
	var legacy := {"version": 1, "floor": 2, "gold": 150, "heroes": [_make_hero()]}
	var result: Dictionary = _migrations.migrate(legacy)
	_check(bool(result["ok"]), "chain: legacy migrates")
	_check((result["steps"] as Array) == ["0->1", "1->2", "2->3"], "chain: steps 0->1->2->3")
	_check(int(result["schema_version"]) == 3 and int(result["migrated_from"]) == 0, "chain: schema 3 from 0")
	var root: Dictionary = result["root"]
	_check(int(root.get("floor", 0)) == 2 and int(root.get("gold", 0)) == 150, "chain: fields preserved")
	_check(int(root.get("world_seed", 0)) == SeedPolicy.world_seed_from_starter(0), "chain: default world_seed from starter_seed 0")
	# Повторная миграция результата идемпотентна и ничего не меняет.
	var again: Dictionary = _migrations.migrate(root)
	_check(bool(again["ok"]) and (again["steps"] as Array).is_empty() and int(again["schema_version"]) == 3, "chain: second migrate is identity")
	_check(_canonical(again["root"]) == _canonical(root), "chain: idempotent root unchanged")
	# Повторная миграция исходного v2 даёт тот же результат.
	var raw_v2 := {"version": 1, "schema_version": 2, "floor": 2, "gold": 150, "heroes": [_make_hero()], "starter_seed": 7}
	var first: Dictionary = _migrations.migrate(raw_v2)
	var second: Dictionary = _migrations.migrate(raw_v2)
	_check(_canonical(first["root"]) == _canonical(second["root"]), "chain: repeated v2 migration deterministic")
	var migrated_again: Dictionary = _migrations.migrate(first["root"])
	_check(_canonical(migrated_again["root"]) == _canonical(first["root"]), "chain: v3 result re-migration idempotent")

# --- 4) v3 roundtrip -------------------------------------------------------------------

func _test_v3_roundtrip_full() -> void:
	_cleanup()
	var manager = SaveManager.new(TEST_PATH)
	var state := _valid_state()
	state["exploration"]["position"] = {"x": 272, "y": 150}
	state["exploration"]["objects"]["floors/floor_001/objects/object_chest_corridors"]["interactions"] = 1.0
	state["npcs"]["floors/camp_foothold/npcs/npc_gatekeeper"]["talk_count"] = 2.0
	state["presentation"]["settings"] = {"audio_master": 0.75, "fullscreen": false, "quality": "high", "fps_limit": 60.0}
	_check(manager.save_game(state), "v3 roundtrip: save succeeds (%s)" % manager.last_save_error)
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManager.LOAD_OK and int(loaded.get("schema_version", 0)) == 3, "v3 roundtrip: load OK schema 3")
	var expected_exploration: Dictionary = state["exploration"].duplicate(true)
	expected_exploration["objects"]["floors/floor_001/objects/object_chest_corridors"]["interactions"] = 1
	expected_exploration["position"] = {"x": 272.0, "y": 150.0}
	# Этап N3b: аддитивные поля забега в exploration (дефолты для старых v3-сейвов).
	expected_exploration["run_floor_id"] = ""
	expected_exploration["run_id"] = 0
	expected_exploration["run_baseline"] = {}
	_check(_canonical(loaded.get("exploration", {})) == _canonical(expected_exploration), "v3 roundtrip: exploration normalized roundtrip")
	var expected_narrative: Dictionary = state["narrative"]
	_check(_canonical(loaded.get("narrative", {})) == _canonical(expected_narrative), "v3 roundtrip: narrative roundtrip")
	var expected_npcs := {"floors/camp_foothold/npcs/npc_gatekeeper": {"met": true, "talk_count": 2}}
	_check(_canonical(loaded.get("npcs", {})) == _canonical(expected_npcs), "v3 roundtrip: npcs roundtrip (talk_count normalized)")
	var expected_presentation := {"visual_costumes": {"h001": "default"}, "locale": "ru", "settings": {"audio_master": 0.75, "fullscreen": false, "quality": "high", "fps_limit": 60}}
	_check(_canonical(loaded.get("presentation", {})) == _canonical(expected_presentation), "v3 roundtrip: presentation roundtrip (settings normalized)")
	_check(String(loaded.get("content_version", "")) == "0.5.0" and int(loaded.get("world_seed", 0)) == 20260101, "v3 roundtrip: content_version/world_seed")
	var raw_file: Variant = JSON.parse_string(FileAccess.get_file_as_string(TEST_PATH))
	_check(typeof(raw_file) == TYPE_DICTIONARY and (raw_file as Dictionary).has("exploration") and (raw_file as Dictionary).has("narrative") and (raw_file as Dictionary).has("npcs") and (raw_file as Dictionary).has("presentation"), "v3 roundtrip: file stores all sections")
	_cleanup()

# --- 5) Негативы типов/лимитов/whitelist v3 ---------------------------------------------

func _test_negative_v3_validation() -> void:
	_cleanup()
	var manager = SaveManager.new(TEST_PATH)
	_check(manager.save_game(_valid_state()), "negative: base v3 save succeeds")
	var cases: Array[Dictionary] = []

	# content_version / world_seed
	var s := _dup_state(); s["content_version"] = 5; cases.append({"name": "content_version int", "state": s})
	s = _dup_state(); s["content_version"] = "   "; cases.append({"name": "content_version empty", "state": s})
	s = _dup_state(); s["content_version"] = "x".repeat(33); cases.append({"name": "content_version too long", "state": s})
	s = _dup_state(); s["content_version"] = null; cases.append({"name": "content_version null", "state": s})
	s = _dup_state(); s["world_seed"] = "1"; cases.append({"name": "world_seed string", "state": s})
	s = _dup_state(); s["world_seed"] = 0; cases.append({"name": "world_seed zero", "state": s})
	s = _dup_state(); s["world_seed"] = -5; cases.append({"name": "world_seed negative", "state": s})
	s = _dup_state(); s["world_seed"] = 1.5; cases.append({"name": "world_seed fractional", "state": s})
	s = _dup_state(); s["world_seed"] = 2147483648; cases.append({"name": "world_seed overflow", "state": s})
	s = _dup_state(); s["world_seed"] = null; cases.append({"name": "world_seed null", "state": s})

	# exploration: тип/поля/координаты/направление/лидер
	s = _dup_state(); s["exploration"] = "x"; cases.append({"name": "exploration not object", "state": s})
	s = _dup_state(); s["exploration"] = null; cases.append({"name": "exploration null", "state": s})
	s = _dup_state(); s["exploration"]["unknown_field"] = 1; cases.append({"name": "exploration unknown field", "state": s})
	s = _dup_state(); s["exploration"]["location_ref"] = 5; cases.append({"name": "location_ref int", "state": s})
	s = _dup_state(); s["exploration"]["location_ref"] = "floors/Bad-Id"; cases.append({"name": "location_ref bad id", "state": s})
	s = _dup_state(); s["exploration"]["room_ref"] = "floors/other_floor/rooms/room_x"; cases.append({"name": "room_ref other floor", "state": s})
	s = _dup_state(); s["exploration"]["room_ref"] = "room_x"; cases.append({"name": "room_ref bad format", "state": s})
	s = _dup_state(); s["exploration"]["position"] = {"x": "1", "y": 2}; cases.append({"name": "position x string", "state": s})
	s = _dup_state(); s["exploration"]["position"] = {"x": 1}; cases.append({"name": "position missing y", "state": s})
	s = _dup_state(); s["exploration"]["position"] = {"x": 1, "y": 2, "z": 3}; cases.append({"name": "position unknown field", "state": s})
	s = _dup_state(); s["exploration"]["position"] = {"x": 1000001, "y": 0}; cases.append({"name": "position out of range", "state": s})
	s = _dup_state(); s["exploration"]["position"] = {"x": NAN, "y": 0}; cases.append({"name": "position nan", "state": s})
	s = _dup_state(); s["exploration"]["facing"] = "north"; cases.append({"name": "facing invalid", "state": s})
	s = _dup_state(); s["exploration"]["leader_hero_id"] = 7; cases.append({"name": "leader id int", "state": s})
	s = _dup_state(); s["exploration"]["leader_hero_id"] = "h".repeat(65); cases.append({"name": "leader id too long", "state": s})

	# visited_locations
	s = _dup_state(); s["exploration"]["visited_locations"] = "x"; cases.append({"name": "visited not array", "state": s})
	s = _dup_state(); s["exploration"]["visited_locations"] = ["floors/floor_001", "floors/floor_001"]; cases.append({"name": "visited duplicate", "state": s})
	s = _dup_state(); s["exploration"]["visited_locations"] = ["bad"]; cases.append({"name": "visited bad ref", "state": s})
	var many_locations: Array = []
	for i in range(65):
		many_locations.append("floors/floor_%d" % i)
	s = _dup_state(); s["exploration"]["visited_locations"] = many_locations; cases.append({"name": "visited too many", "state": s})

	# rooms
	s = _dup_state(); s["exploration"]["rooms"] = []; cases.append({"name": "rooms not object", "state": s})
	s = _dup_state(); s["exploration"]["rooms"] = {"floors/f/rooms/Bad-Id": {"visited": true}}; cases.append({"name": "rooms bad key", "state": s})
	s = _dup_state(); s["exploration"]["rooms"] = {"floors/f/rooms/r": "x"}; cases.append({"name": "rooms entry not object", "state": s})
	s = _dup_state(); s["exploration"]["rooms"] = {"floors/f/rooms/r": {"visited": true, "extra": 1}}; cases.append({"name": "rooms entry unknown field", "state": s})
	s = _dup_state(); s["exploration"]["rooms"] = {"floors/f/rooms/r": {"visited": "yes"}}; cases.append({"name": "rooms visited not bool", "state": s})
	var many_rooms := {}
	for i in range(513):
		many_rooms["floors/f/rooms/room_%d" % i] = {"visited": true, "cleared": false}
	s = _dup_state(); s["exploration"]["rooms"] = many_rooms; cases.append({"name": "rooms too many", "state": s})

	# objects
	s = _dup_state(); s["exploration"]["objects"] = "x"; cases.append({"name": "objects not object", "state": s})
	s = _dup_state(); s["exploration"]["objects"] = {"floors/f/objects/Bad": {"state": "used"}}; cases.append({"name": "objects bad key", "state": s})
	s = _dup_state(); s["exploration"]["objects"] = {"floors/f/objects/o": "x"}; cases.append({"name": "objects entry not object", "state": s})
	s = _dup_state(); s["exploration"]["objects"] = {"floors/f/objects/o": {"state": "used", "extra": 1}}; cases.append({"name": "objects unknown field", "state": s})
	s = _dup_state(); s["exploration"]["objects"] = {"floors/f/objects/o": {"state": "x".repeat(33)}}; cases.append({"name": "objects state too long", "state": s})
	s = _dup_state(); s["exploration"]["objects"] = {"floors/f/objects/o": {"interactions": -1}}; cases.append({"name": "objects interactions negative", "state": s})
	s = _dup_state(); s["exploration"]["objects"] = {"floors/f/objects/o": {"interactions": 1.5}}; cases.append({"name": "objects interactions fractional", "state": s})
	s = _dup_state(); s["exploration"]["objects"] = {"floors/f/objects/o": {"consumed": "yes"}}; cases.append({"name": "objects consumed not bool", "state": s})

	# encounters_done / flags / discovered / triggers / encounters / reward_claims
	s = _dup_state(); s["exploration"]["encounters_done"] = ["floors/f/objects/o"]; cases.append({"name": "encounters_done bad ref", "state": s})
	s = _dup_state(); s["exploration"]["encounters_done"] = ["floors/f/encounters/e", "floors/f/encounters/e"]; cases.append({"name": "encounters_done duplicate", "state": s})
	s = _dup_state(); s["exploration"]["flags"] = {"flag": false}; cases.append({"name": "flags not true", "state": s})
	s = _dup_state(); s["exploration"]["flags"] = {"flag": 1}; cases.append({"name": "flags non-bool", "state": s})
	s = _dup_state(); s["exploration"]["flags"] = {"": true}; cases.append({"name": "flags empty key", "state": s})
	s = _dup_state(); s["exploration"]["flags"] = {"f".repeat(65): true}; cases.append({"name": "flags key too long", "state": s})
	s = _dup_state(); s["exploration"]["discovered"] = {"floors/f/objects/o": true}; cases.append({"name": "discovered bad key", "state": s})
	s = _dup_state(); s["exploration"]["triggers"] = {"floors/f/objects/o": true}; cases.append({"name": "triggers bad key", "state": s})
	s = _dup_state(); s["exploration"]["encounters"] = {"floors/f/encounters/e": {"triggered": "yes"}}; cases.append({"name": "encounters triggered not bool", "state": s})
	s = _dup_state(); s["exploration"]["encounters"] = {"floors/f/encounters/e": {"extra": true}}; cases.append({"name": "encounters unknown field", "state": s})
	s = _dup_state(); s["exploration"]["encounters"] = {"floors/f/encounters/e": {"trigger_ref": "x".repeat(161)}}; cases.append({"name": "encounters trigger_ref too long", "state": s})
	# Этап 4: аддитивное поле attempts (счётчик попыток встречи).
	s = _dup_state(); s["exploration"]["encounters"] = {"floors/f/encounters/e": {"attempts": "1"}}; cases.append({"name": "encounters attempts string", "state": s})
	s = _dup_state(); s["exploration"]["encounters"] = {"floors/f/encounters/e": {"attempts": -1}}; cases.append({"name": "encounters attempts negative", "state": s})
	s = _dup_state(); s["exploration"]["encounters"] = {"floors/f/encounters/e": {"attempts": 1.5}}; cases.append({"name": "encounters attempts fractional", "state": s})
	s = _dup_state(); s["exploration"]["encounters"] = {"floors/f/encounters/e": {"attempts": 1000001}}; cases.append({"name": "encounters attempts too big", "state": s})
	s = _dup_state(); s["exploration"]["encounters"] = {"floors/f/encounters/e": {"attempts": true}}; cases.append({"name": "encounters attempts bool", "state": s})
	s = _dup_state(); s["exploration"]["reward_claims"] = {"floors/f/objects/o": true}; cases.append({"name": "reward_claims bad key", "state": s})
	s = _dup_state(); s["exploration"]["reward_claims"] = {"floors/f/rewards/r": false}; cases.append({"name": "reward_claims not true", "state": s})

	# world_items
	s = _dup_state(); s["exploration"]["world_items"] = "x"; cases.append({"name": "world_items not object", "state": s})
	s = _dup_state(); s["exploration"]["world_items"] = {"Bad-Id": {"id": "Bad-Id", "name": "N", "category": "loot", "quantity": 1}}; cases.append({"name": "world_items bad key", "state": s})
	s = _dup_state(); s["exploration"]["world_items"] = {"item_a": "x"}; cases.append({"name": "world_items entry not object", "state": s})
	s = _dup_state(); s["exploration"]["world_items"] = {"item_a": {"id": "item_a", "name": "N", "category": "loot"}}; cases.append({"name": "world_items missing quantity", "state": s})
	s = _dup_state(); s["exploration"]["world_items"] = {"item_a": {"id": "item_b", "name": "N", "category": "loot", "quantity": 1}}; cases.append({"name": "world_items id mismatch", "state": s})
	s = _dup_state(); s["exploration"]["world_items"] = {"item_a": {"id": "item_a", "name": "N", "category": "loot", "quantity": 0}}; cases.append({"name": "world_items quantity zero", "state": s})
	s = _dup_state(); s["exploration"]["world_items"] = {"item_a": {"id": "item_a", "name": "N", "category": "loot", "quantity": 1.5}}; cases.append({"name": "world_items quantity fractional", "state": s})
	s = _dup_state(); s["exploration"]["world_items"] = {"item_a": {"id": "item_a", "name": "", "category": "loot", "quantity": 1}}; cases.append({"name": "world_items name empty", "state": s})
	s = _dup_state(); s["exploration"]["world_items"] = {"item_a": {"id": "item_a", "name": "N", "category": "loot", "quantity": 1, "extra": 1}}; cases.append({"name": "world_items unknown field", "state": s})

	# narrative
	s = _dup_state(); s["narrative"] = "x"; cases.append({"name": "narrative not object", "state": s})
	s = _dup_state(); s["narrative"]["extra"] = 1; cases.append({"name": "narrative unknown field", "state": s})
	s = _dup_state(); s["narrative"]["flags"] = {"f": false}; cases.append({"name": "narrative flags not true", "state": s})
	s = _dup_state(); s["narrative"]["seen"] = "x"; cases.append({"name": "narrative seen not array", "state": s})
	s = _dup_state(); s["narrative"]["seen"] = ["a", "a"]; cases.append({"name": "narrative seen duplicate", "state": s})
	s = _dup_state(); s["narrative"]["seen"] = [1]; cases.append({"name": "narrative seen non-string", "state": s})
	s = _dup_state(); s["narrative"]["codex"] = [""]; cases.append({"name": "narrative codex empty", "state": s})
	s = _dup_state(); s["narrative"]["arc"] = 5; cases.append({"name": "narrative arc int", "state": s})
	s = _dup_state(); s["narrative"]["arc"] = "a".repeat(65); cases.append({"name": "narrative arc too long", "state": s})
	s = _dup_state(); s["narrative"]["hero_beats"] = "x"; cases.append({"name": "hero_beats not object", "state": s})
	s = _dup_state(); s["narrative"]["hero_beats"] = {"Bad-Id": ["beat"]}; cases.append({"name": "hero_beats bad hero id", "state": s})
	s = _dup_state(); s["narrative"]["hero_beats"] = {"h001": "beat"}; cases.append({"name": "hero_beats entry not array", "state": s})
	s = _dup_state(); s["narrative"]["hero_beats"] = {"h001": ["a", "a"]}; cases.append({"name": "hero_beats duplicate beat", "state": s})

	# npcs
	s = _dup_state(); s["npcs"] = "x"; cases.append({"name": "npcs not object", "state": s})
	s = _dup_state(); s["npcs"] = {"floors/f/objects/o": {"met": true}}; cases.append({"name": "npcs bad key", "state": s})
	s = _dup_state(); s["npcs"] = {"floors/f/npcs/n": "x"}; cases.append({"name": "npcs entry not object", "state": s})
	s = _dup_state(); s["npcs"] = {"floors/f/npcs/n": {"met": true, "extra": 1}}; cases.append({"name": "npcs unknown field", "state": s})
	s = _dup_state(); s["npcs"] = {"floors/f/npcs/n": {"met": "yes"}}; cases.append({"name": "npcs met not bool", "state": s})
	s = _dup_state(); s["npcs"] = {"floors/f/npcs/n": {"talk_count": -1}}; cases.append({"name": "npcs talk_count negative", "state": s})
	s = _dup_state(); s["npcs"] = {"floors/f/npcs/n": {"talk_count": 1.5}}; cases.append({"name": "npcs talk_count fractional", "state": s})
	s = _dup_state(); s["npcs"] = {"floors/f/npcs/n": {"met": true}, " floors/f/npcs/n ": {"met": true}}; cases.append({"name": "npcs duplicate normalized key", "state": s})

	# presentation
	s = _dup_state(); s["presentation"] = "x"; cases.append({"name": "presentation not object", "state": s})
	s = _dup_state(); s["presentation"]["extra"] = 1; cases.append({"name": "presentation unknown field", "state": s})
	s = _dup_state(); s["presentation"]["visual_costumes"] = "x"; cases.append({"name": "costumes not object", "state": s})
	s = _dup_state(); s["presentation"]["visual_costumes"] = {"Bad-Id": "default"}; cases.append({"name": "costumes bad hero id", "state": s})
	s = _dup_state(); s["presentation"]["visual_costumes"] = {"h001": ""}; cases.append({"name": "costumes empty costume", "state": s})
	s = _dup_state(); s["presentation"]["visual_costumes"] = {"h001": "Bad-Costume"}; cases.append({"name": "costumes bad costume", "state": s})
	s = _dup_state(); s["presentation"]["locale"] = 5; cases.append({"name": "locale int", "state": s})
	s = _dup_state(); s["presentation"]["locale"] = ""; cases.append({"name": "locale empty", "state": s})
	s = _dup_state(); s["presentation"]["locale"] = "ру"; cases.append({"name": "locale non-ascii", "state": s})
	s = _dup_state(); s["presentation"]["locale"] = "x".repeat(17); cases.append({"name": "locale too long", "state": s})
	s = _dup_state(); s["presentation"]["settings"] = "x"; cases.append({"name": "settings not object", "state": s})
	s = _dup_state(); s["presentation"]["settings"] = {"": 1}; cases.append({"name": "settings empty key", "state": s})
	s = _dup_state(); s["presentation"]["settings"] = {"volume": []}; cases.append({"name": "settings array value", "state": s})
	s = _dup_state(); s["presentation"]["settings"] = {"volume": null}; cases.append({"name": "settings null value", "state": s})
	s = _dup_state(); s["presentation"]["settings"] = {"volume": "x".repeat(129)}; cases.append({"name": "settings string too long", "state": s})
	s = _dup_state(); s["presentation"]["settings"] = {"a": 1, " a ": 2}; cases.append({"name": "settings duplicate normalized key", "state": s})
	var many_settings := {}
	for i in range(65):
		many_settings["setting_%d" % i] = i
	s = _dup_state(); s["presentation"]["settings"] = many_settings; cases.append({"name": "settings too many", "state": s})

	for test_case in cases:
		var case_name := String(test_case["name"])
		var rejected: bool = not manager.save_game(test_case["state"])
		_check(rejected, "negative (%s): rejected" % case_name)
		_check(not manager.last_save_error.is_empty(), "negative (%s): error reported" % case_name)
	# Ни одна отклонённая запись не изменила файл.
	var preserved: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManager.LOAD_OK and String(preserved.get("content_version", "")) == "0.5.0" and int(preserved.get("world_seed", 0)) == 20260101, "negative: rejected saves do not overwrite valid v3 file")
	# Этап 4: валидное attempts сохраняется и читается (аддитивно, v3).
	var attempts_state := _dup_state()
	attempts_state["exploration"]["encounters"] = {"floors/floor_001/encounters/encounter_training_hall": {"triggered": false, "cleared": false, "trigger_ref": "trigger_training_encounter", "attempts": 3}}
	_check(manager.save_game(attempts_state), "attempts: valid state saved")
	var attempts_loaded: Dictionary = manager.load_game()
	var attempts_entry: Dictionary = ((attempts_loaded.get("exploration", {}) as Dictionary).get("encounters", {}) as Dictionary).get("floors/floor_001/encounters/encounter_training_hall", {}) if typeof(attempts_loaded.get("exploration", null)) == TYPE_DICTIONARY else {}
	_check(int(attempts_entry.get("attempts", 0)) == 3 and bool(attempts_entry.get("triggered", true)) == false and bool(attempts_entry.get("cleared", true)) == false, "attempts: saved/loaded roundtrip (%s)" % str(attempts_entry))
	_cleanup()

# --- 6) Сырой v3: отсутствующие секции / неизвестные корневые поля ----------------------

func _test_raw_v3_structure_and_whitelist() -> void:
	_cleanup()
	var manager = SaveManager.new(TEST_PATH)
	_check(manager.save_game(_valid_state()), "raw v3: base saved")
	var base_raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TEST_PATH))
	for missing_key in ["content_version", "world_seed", "exploration", "narrative", "npcs", "presentation"]:
		_cleanup()
		var missing: Dictionary = base_raw.duplicate(true)
		missing.erase(missing_key)
		_write_raw(JSON.stringify(missing))
		var missing_manager = SaveManager.new(TEST_PATH)
		var loaded: Dictionary = missing_manager.load_game()
		_check(loaded.is_empty() and missing_manager.last_load_status == SaveManager.LOAD_INVALID_STRUCTURE, "raw v3: missing %s rejected" % missing_key)
		_check(not missing_manager.last_archived_path.is_empty() and FileAccess.file_exists(missing_manager.last_archived_path), "raw v3: missing %s archived" % missing_key)
	_cleanup()
	var unknown: Dictionary = base_raw.duplicate(true)
	unknown["future_extra"] = {"a": 1}
	_write_raw(JSON.stringify(unknown))
	var unknown_manager = SaveManager.new(TEST_PATH)
	var unknown_loaded: Dictionary = unknown_manager.load_game()
	_check(unknown_loaded.is_empty() and unknown_manager.last_load_status == SaveManager.LOAD_INVALID_STRUCTURE, "raw v3: unknown root field rejected")
	_check(not unknown_manager.last_archived_path.is_empty() and FileAccess.file_exists(unknown_manager.last_archived_path), "raw v3: unknown root field archived")
	_cleanup()

# --- 7) Будущая версия >3 не перезаписывается, архив + сообщение -------------------------

func _test_future_version_not_overwritten() -> void:
	_cleanup()
	var manager = SaveManager.new(TEST_PATH)
	_check(manager.save_game(_valid_state()), "future: first save")
	_check(manager.save_game(_valid_state()), "future: second save creates backup")
	var future_raw := JSON.stringify({
		"version": 1,
		"schema_version": 4,
		"future_only": {"new_format": true},
		"gold": 999999
	})
	_write_raw(future_raw)
	var inspect = SaveManager.new(TEST_PATH)
	var loaded: Dictionary = inspect.load_game()
	_check(loaded.is_empty(), "future: load returns empty")
	_check(inspect.last_load_status == SaveRepository.LOAD_UNSUPPORTED_VERSION, "future: UNSUPPORTED_VERSION status")
	_check(inspect.last_found_version == 4, "future: found version 4 reported")
	_check(not inspect.last_archived_path.is_empty() and FileAccess.file_exists(inspect.last_archived_path), "future: archived copy exists")
	if not inspect.last_archived_path.is_empty():
		_check(FileAccess.get_file_as_string(inspect.last_archived_path) == future_raw, "future: archived copy preserves original bytes")
	_check(not FileAccess.file_exists(TEST_PATH), "future: primary moved aside, not silently replaced")
	_check(FileAccess.file_exists(TEST_PATH + ".bak"), "future: backup is preserved")
	var backup_manager = SaveManager.new(TEST_PATH + ".bak")
	var backup_loaded: Dictionary = backup_manager.load_game()
	_check(backup_manager.last_load_status == SaveManager.LOAD_OK and int(backup_loaded.get("gold", 0)) == 150, "future: backup remains valid v3 save")
	var after_future_load = SaveManager.new(TEST_PATH)
	var after_future_payload: Dictionary = after_future_load.load_game()
	_check(after_future_load.last_load_status == SaveRepository.LOAD_RECOVERED_FROM_BACKUP and int(after_future_payload.get("gold", 0)) == 150, "future: no v3 primary; backup still recoverable until explicit new save")
	# Только явное новое сохранение создаёт новый файл; архив будущей версии остаётся.
	var archived_path: String = inspect.last_archived_path
	_check(manager.save_game(_valid_state()), "future: explicit new save succeeds")
	_check(FileAccess.file_exists(archived_path), "future: archived future save survives new save")
	_cleanup()

# --- 8) Битый JSON / бэкап / rollback ---------------------------------------------------

func _test_corrupt_and_backup_rollback() -> void:
	_cleanup()
	var manager = SaveManager.new(TEST_PATH)
	_check(manager.save_game(_valid_state()), "corrupt: first save")
	var state2 := _valid_state()
	state2["gold"] = 777
	state2["exploration"]["flags"]["second_save"] = true
	_check(manager.save_game(state2), "corrupt: second save")
	_write_raw("{ broken json")
	var recovered = SaveManager.new(TEST_PATH)
	var loaded: Dictionary = recovered.load_game()
	_check(recovered.last_load_status == SaveRepository.LOAD_RECOVERED_FROM_BACKUP, "corrupt: recovered from backup")
	_check(int(loaded.get("schema_version", 0)) == 3 and int(loaded.get("gold", 0)) == 150, "corrupt: backup v3 loaded")
	_check(not (loaded.get("exploration", {}).get("flags", {}) as Dictionary).has("second_save"), "corrupt: backup keeps previous exploration state")
	_check(not recovered.last_archived_path.is_empty() and FileAccess.file_exists(recovered.last_archived_path), "corrupt: damaged primary archived")
	# Rollback: неудачное сохранение (валидация) не перезаписывает ни primary, ни backup.
	_cleanup()
	var rollback = SaveManager.new(TEST_PATH)
	_check(rollback.save_game(_valid_state()), "rollback: first save")
	var state_b := _valid_state()
	state_b["gold"] = 555
	_check(rollback.save_game(state_b), "rollback: second save")
	var state_c := _valid_state()
	state_c["gold"] = 999
	state_c["exploration"] = {"location_ref": 42}
	_check(not rollback.save_game(state_c), "rollback: invalid third save rejected")
	var after_primary: Dictionary = SaveManager.new(TEST_PATH).load_game()
	var after_backup: Dictionary = SaveManager.new(TEST_PATH + ".bak").load_game()
	_check(int(after_primary.get("gold", 0)) == 555, "rollback: primary still previous state")
	_check(int(after_backup.get("gold", 0)) == 150, "rollback: backup still older state")
	_check(FileAccess.file_exists(TEST_PATH) and FileAccess.file_exists(TEST_PATH + ".bak"), "rollback: both files intact")
	_cleanup()


# --- 9) Приёмочные границы лимитов v3 -------------------------------------------------

func _test_boundary_limits_v3() -> void:
	_cleanup()
	var state := _valid_state()
	state["content_version"] = "x".repeat(32)
	var visited: Array = []
	var flags := {}
	var rooms := {}
	for i in range(64):
		visited.append("floors/floor_%d" % i)
	for i in range(512):
		flags["flag_%d" % i] = true
	for i in range(512):
		rooms["floors/floor_001/rooms/room_%d" % i] = {"visited": true, "cleared": false}
	var items := {}
	for i in range(64):
		var item_id := "item_%d" % i
		items[item_id] = {"id": item_id, "name": "Предмет", "category": "loot", "quantity": 1}
	state["exploration"]["visited_locations"] = visited
	state["exploration"]["flags"] = flags
	state["exploration"]["rooms"] = rooms
	state["exploration"]["world_items"] = items
	state["npcs"] = {}
	for i in range(64):
		state["npcs"]["floors/floor_001/npcs/npc_%d" % i] = {"met": true, "talk_count": i}
	var manager = SaveManager.new(TEST_PATH)
	_check(manager.save_game(state), "boundary: exact limits accepted (%s)" % manager.last_save_error)
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManager.LOAD_OK, "boundary: loaded OK")
	_check((loaded.get("exploration", {}) as Dictionary).get("visited_locations", []).size() == 64, "boundary: 64 visited_locations kept")
	_check((loaded.get("exploration", {}) as Dictionary).get("flags", {}).size() == 512, "boundary: 512 flags kept")
	_check((loaded.get("exploration", {}) as Dictionary).get("rooms", {}).size() == 512, "boundary: 512 rooms kept")
	_check((loaded.get("exploration", {}) as Dictionary).get("world_items", {}).size() == 64, "boundary: 64 world_items kept")
	_check((loaded.get("npcs", {}) as Dictionary).size() == 64, "boundary: 64 npcs kept")
	_check(String(loaded.get("content_version", "")).length() == 32, "boundary: 32-char content_version kept")
	# 65 локаций и 513 флагов отклоняются.
	var too_many_locations := state.duplicate(true)
	(too_many_locations["exploration"]["visited_locations"] as Array).append("floors/floor_64")
	var guard = SaveManager.new(TEST_PATH)
	_check(not guard.save_game(too_many_locations), "boundary: 65 visited_locations rejected")
	var too_many_flags := state.duplicate(true)
	too_many_flags["exploration"]["flags"]["flag_512"] = true
	_check(not guard.save_game(too_many_flags), "boundary: 513 flags rejected")
	_check(guard.load_game().get("exploration", {}).get("visited_locations", []).size() == 64, "boundary: rejected saves do not overwrite valid file")
	_cleanup()
