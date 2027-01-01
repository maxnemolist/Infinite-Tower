extends SceneTree
## Этап 2B: контент существ (CreatureContentLoader / CreatureContentAdapter):
## реальные существа этажа 1 (структура, статы, варианты/элита/босс, PNG 48×48),
## ContentRegistry kind "creatures", валидация и негативные фикстуры.

const ContentRegistry = preload("res://scripts/infrastructure/content/content_registry.gd")
const CreatureContentLoader = preload("res://scripts/infrastructure/content/creature_content_loader.gd")
const CreatureContentAdapter = preload("res://scripts/infrastructure/content/creature_content_adapter.gd")
const FloorContentAdapter = preload("res://scripts/infrastructure/content/floor_content_adapter.gd")
const GameSession = preload("res://scripts/application/game_session.gd")

const TEST_BASE := "user://creature_content_tests/content"
const TEST_SAVE := "user://creature_content_tests/save.json"

var _passed := 0
var _failed := 0

func _init() -> void:
	_test_real_creatures()
	_test_real_validation()
	_test_session_integration()
	_test_fixture_positive()
	_test_negative_cases()
	_test_boundaries()
	_cleanup()
	print("\nCreature content tests: %d passed, %d failed" % [_passed, _failed])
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

func _real_registry():
	var registry = ContentRegistry.new()
	var adapter = CreatureContentAdapter.new()
	adapter.register(registry)
	var floor_adapter = FloorContentAdapter.new()
	floor_adapter.register(registry)
	return {"registry": registry, "adapter": adapter, "floor_adapter": floor_adapter}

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

# --- Реальные существа ----------------------------------------------------------------

func _test_real_creatures() -> void:
	var ctx = _real_registry()
	var registry = ctx["registry"]
	var adapter = ctx["adapter"]
	_check(registry.load_manifest(), "real: manifest loads")
	_check(registry.list_ids("creatures") == PackedStringArray(["ruin_keeper", "ruin_sentinel", "training_automaton"]), "real: creatures index lists 3 species (%s)" % str(registry.list_ids("creatures")))
	_check((registry.read_index("creatures").get("entries", []) as Array).size() == 3, "real: creatures index has 3 entries")
	var expected := {
		"ruin_sentinel": {"name": "Страж-автоматон", "type": "construct", "level": 2, "boss": false},
		"training_automaton": {"name": "Учебный автоматон", "type": "guardian", "level": 3, "boss": false},
		"ruin_keeper": {"name": "Хранитель руин", "type": "boss", "level": 5, "boss": true},
	}
	for creature_id in expected.keys():
		var creature_id_text := String(creature_id)
		var info: Dictionary = expected[creature_id]
		var result: Dictionary = adapter.load_creature(registry, creature_id_text)
		_check(bool(result.get("ok", false)), "real %s: loads clean (%s)" % [creature_id_text, _codes(result.get("errors", []))])
		var model: Dictionary = result.get("model", {})
		_check(String(model.get("ref", "")) == "creatures/%s" % creature_id_text, "real %s: ref" % creature_id_text)
		_check(String(model.get("name", "")) == String(info["name"]), "real %s: name" % creature_id_text)
		_check(String(model.get("type", "")) == String(info["type"]), "real %s: type" % creature_id_text)
		_check(int(model.get("level", 0)) == int(info["level"]), "real %s: level" % creature_id_text)
		_check(not String(model.get("description", "")).is_empty() and not String(model.get("origin", "")).is_empty(), "real %s: description/origin" % creature_id_text)
		var stats: Dictionary = model.get("stats", {})
		for stat_key in ["hp", "attack", "defense", "speed"]:
			_check(int(stats.get(stat_key, 0)) > 0 or stat_key != "hp", "real %s: stats.%s positive" % [creature_id_text, stat_key])
		_check((model.get("traits", []) as Array).size() >= 1, "real %s: traits" % creature_id_text)
		_check((model.get("abilities", []) as Array).size() >= 1, "real %s: abilities" % creature_id_text)
		for raw_ability in (model.get("abilities", []) as Array):
			var ability: Dictionary = raw_ability
			_check(not String(ability.get("name", "")).is_empty() and not String(ability.get("description", "")).is_empty(), "real %s: ability %s filled" % [creature_id_text, String(ability.get("id", ""))])
		var prefs: Dictionary = model.get("tactical_preferences", {})
		_check(["nearest", "weakest", "strongest", "random"].has(String(prefs.get("targeting", ""))), "real %s: targeting" % creature_id_text)
		_check(["melee", "ranged", "mixed"].has(String(prefs.get("engagement", ""))), "real %s: engagement" % creature_id_text)
		_check(["passive", "normal", "aggressive"].has(String(prefs.get("aggression", ""))), "real %s: aggression" % creature_id_text)
		var behavior: Dictionary = model.get("behavior", {})
		_check(int(behavior.get("aggro_radius_px", -1)) >= 0, "real %s: aggro radius" % creature_id_text)
		_check(typeof(behavior.get("patrol")) == TYPE_BOOL, "real %s: patrol bool" % creature_id_text)
		var variants: Array = model.get("variants", [])
		_check(variants.size() >= 2, "real %s: variants >= 2" % creature_id_text)
		var variant_ids := {}
		var has_elite := false
		var has_boss := false
		for raw_variant in variants:
			var variant: Dictionary = raw_variant
			var variant_id := String(variant.get("id", ""))
			_check(not variant_ids.has(variant_id), "real %s: variant id unique %s" % [creature_id_text, variant_id])
			variant_ids[variant_id] = true
			_check(not String(variant.get("name", "")).is_empty(), "real %s: variant %s name" % [creature_id_text, variant_id])
			_check(int(variant.get("level", 0)) >= 1, "real %s: variant %s level" % [creature_id_text, variant_id])
			_check(float(variant.get("stat_multiplier", 0.0)) >= 0.25, "real %s: variant %s multiplier" % [creature_id_text, variant_id])
			has_elite = has_elite or bool(variant.get("is_elite", false))
			has_boss = has_boss or bool(variant.get("is_boss", false))
		_check(has_elite, "real %s: elite variant present" % creature_id_text)
		_check(has_boss == bool(info["boss"]), "real %s: boss variant flag" % creature_id_text)
		if creature_id_text == "ruin_sentinel":
			_check(variant_ids.has("patrol"), "real sentinel: patrol variant present")
		if creature_id_text == "training_automaton":
			_check(variant_ids.has("stone_guard") and String((variants[0] as Dictionary).get("name", "")) == "Каменный страж", "real automaton: stone_guard variant")
		if creature_id_text == "ruin_keeper":
			_check(variant_ids.has("keeper") and variant_ids.has("true_keeper"), "real keeper: keeper/true_keeper variants")
		var visuals: Dictionary = model.get("visuals", {})
		var sprite_path := String(visuals.get("sprite_path", ""))
		_check(sprite_path.begins_with("res://content/creatures/%s/sprites/" % creature_id_text), "real %s: sprite path under species dir (%s)" % [creature_id_text, sprite_path])
		_check(FileAccess.file_exists(sprite_path), "real %s: sprite file exists" % creature_id_text)
		var image := Image.new()
		_check(image.load_png_from_buffer(FileAccess.get_file_as_bytes(sprite_path)) == OK, "real %s: sprite PNG decodes" % creature_id_text)
		_check(image.get_width() == 48 and image.get_height() == 48, "real %s: sprite 48x48" % creature_id_text)
		_check(image.detect_alpha() != Image.ALPHA_NONE, "real %s: sprite has transparency" % creature_id_text)
		var frame_size: Dictionary = visuals.get("frame_size", {})
		_check(int(frame_size.get("width", 0)) == 48 and int(frame_size.get("height", 0)) == 48, "real %s: frame_size 48x48" % creature_id_text)
		_check(typeof(visuals.get("anchor", null)) == TYPE_DICTIONARY, "real %s: anchor object" % creature_id_text)

func _test_real_validation() -> void:
	var ctx = _real_registry()
	var registry = ctx["registry"]
	var adapter = ctx["adapter"]
	_check(registry.load_manifest(), "real validation: manifest")
	var errors: Array = registry.validate_all()
	_check(errors.is_empty(), "real validation: registry.validate_all clean (%s)" % _codes(errors))
	var creature_errors: Array = adapter.validate_creatures(registry)
	_check(creature_errors.is_empty(), "real validation: validate_creatures clean (%s)" % _codes(creature_errors))
	var missing: Dictionary = adapter.load_creature(registry, "no_such_creature")
	_check(not bool(missing.get("ok", true)) and _has_code(missing.get("errors", []), "unknown_ref"), "real validation: unknown creature -> unknown_ref")
	_check(registry.available_kinds().has("creatures"), "real validation: kinds include creatures")
	var ids: PackedStringArray = registry.list_ids("creatures")
	_check(ids.size() == 3, "real validation: list_ids creatures = 3")

func _test_session_integration() -> void:
	_remove_dir_recursive(TEST_BASE.get_base_dir())
	var session = GameSession.new(TEST_SAVE)
	_check(session.get_creature_ids() == PackedStringArray(["ruin_keeper", "ruin_sentinel", "training_automaton"]), "session: get_creature_ids")
	var result: Dictionary = session.load_creature_model("ruin_keeper")
	_check(bool(result.get("ok", false)) and String((result.get("model", {}) as Dictionary).get("name", "")) == "Хранитель руин", "session: load_creature_model")
	var missing: Dictionary = session.load_creature_model("ghost")
	_check(not bool(missing.get("ok", true)), "session: unknown creature fails")

# --- Фикстура -------------------------------------------------------------------------

func _fixture_creature() -> Dictionary:
	return {
		"schema_version": 1,
		"id": "test_golem",
		"name": "Тестовый голем",
		"description": "Фикстура существа",
		"type": "construct",
		"origin": "Тестовый полигон",
		"level": 2,
		"stats": {"hp": 30, "attack": 6, "defense": 2, "speed": 1},
		"traits": ["construct"],
		"abilities": [
			{"id": "slam", "name": "Удар", "description": "Простой удар.", "type": "attack"},
		],
		"tactical_preferences": {"targeting": "nearest", "engagement": "melee", "aggression": "normal"},
		"behavior": {"patrol": true, "aggro_radius_px": 96, "idle_behavior": "Стоит на посту."},
		"variants": [
			{"id": "basic", "name": "Обычный голем", "level": 2, "stat_multiplier": 1.0, "is_elite": false, "is_boss": false, "flags": []},
			{"id": "elite", "name": "Элитный голем", "level": 3, "stat_multiplier": 1.3, "is_elite": true, "is_boss": false, "flags": ["elite"]},
		],
		"visuals": {
			"sprite": "sprites/idle.png",
			"frame_size": {"width": 48, "height": 48},
			"anchor": {"x": 24, "y": 46},
		},
		"sounds": {"attack_ref": null},
		"rpg_ref": null,
	}

func _write_json(path: String, data: Variant) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data, "  "))
	file.close()

func _write_png(path: String, width: int, height: int) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var image := Image.create(width, height, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	for y in range(height / 2, height):
		for x in range(width / 2, width):
			image.set_pixel(x, y, Color(0.4, 0.6, 0.8, 1.0))
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(image.save_png_to_buffer())
	file.close()

func _write_fixture(mutator: Callable = Callable()) -> String:
	_remove_dir_recursive(TEST_BASE)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_BASE))
	_write_json(TEST_BASE.path_join("manifest.json"), {"schema_version": 1, "content_version": "9.9.9", "kinds": ["creatures"], "packs": []})
	_write_json(TEST_BASE.path_join("creatures/index.json"), {"schema_version": 1, "kind": "creatures", "entries": [{"id": "test_golem", "path": "creatures/test_golem/creature.json"}]})
	_write_json(TEST_BASE.path_join("creatures/test_golem/creature.json"), _fixture_creature())
	_write_png(TEST_BASE.path_join("creatures/test_golem/sprites/idle.png"), 48, 48)
	if mutator.is_valid():
		mutator.call(TEST_BASE)
	return TEST_BASE

func _load_errors(base: String) -> Array:
	var registry = ContentRegistry.new()
	registry.configure(base, {})
	var adapter = CreatureContentAdapter.new()
	adapter.register(registry)
	if not registry.load_manifest():
		return registry.errors().duplicate(true)
	var result: Dictionary = adapter.load_creature(registry, "test_golem")
	return result.get("errors", [])

func _test_fixture_positive() -> void:
	var base := _write_fixture()
	var registry = ContentRegistry.new()
	registry.configure(base, {})
	var adapter = CreatureContentAdapter.new()
	adapter.register(registry)
	_check(registry.load_manifest(), "fixture: manifest loads")
	var errors: Array = registry.validate_all()
	_check(errors.is_empty(), "fixture: registry.validate_all clean (%s)" % _codes(errors))
	var result: Dictionary = adapter.load_creature(registry, "test_golem")
	_check(bool(result.get("ok", false)), "fixture: creature loads (%s)" % _codes(result.get("errors", [])))
	var model: Dictionary = result.get("model", {})
	_check((model.get("variants", []) as Array).size() == 2, "fixture: two variants")
	_check((model.get("abilities", []) as Array).size() == 1, "fixture: one ability")
	_check(String(model.get("rpg_ref", "")) == "", "fixture: rpg_ref default empty")
	_check(adapter.validate_creatures(registry).is_empty(), "fixture: validate_creatures clean")

func _expect_negative(label: String, mutator: Callable, expected_code: String) -> void:
	var base := _write_fixture(mutator)
	var errors := _load_errors(base)
	_check(_has_code(errors, expected_code), "negative: %s -> %s (got %s)" % [label, expected_code, _codes(errors)])

func _neg_future_schema(b: String) -> void:
	var data := _fixture_creature()
	data["schema_version"] = 99
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_bad_type(b: String) -> void:
	var data := _fixture_creature()
	data["type"] = "dragon"
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_bad_id(b: String) -> void:
	var data := _fixture_creature()
	data["id"] = "other"
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_missing_name(b: String) -> void:
	var data := _fixture_creature()
	data["name"] = ""
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_missing_stats(b: String) -> void:
	var data := _fixture_creature()
	data.erase("stats")
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_hp_zero(b: String) -> void:
	var data := _fixture_creature()
	data["stats"]["hp"] = 0
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_negative_attack(b: String) -> void:
	var data := _fixture_creature()
	data["stats"]["attack"] = -1
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_unknown_stat(b: String) -> void:
	var data := _fixture_creature()
	data["stats"]["luck"] = 5
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_duplicate_ability(b: String) -> void:
	var data := _fixture_creature()
	(data["abilities"] as Array).append((data["abilities"] as Array)[0])
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_bad_ability_type(b: String) -> void:
	var data := _fixture_creature()
	data["abilities"][0]["type"] = "magic"
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_duplicate_variant(b: String) -> void:
	var data := _fixture_creature()
	(data["variants"] as Array).append({"id": "basic", "name": "Дубль", "level": 2})
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_variant_level(b: String) -> void:
	var data := _fixture_creature()
	data["variants"][0]["level"] = 0
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_variant_multiplier(b: String) -> void:
	var data := _fixture_creature()
	data["variants"][0]["stat_multiplier"] = 9.0
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_variant_bool(b: String) -> void:
	var data := _fixture_creature()
	data["variants"][0]["is_elite"] = "yes"
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_tactical(b: String) -> void:
	var data := _fixture_creature()
	data["tactical_preferences"]["targeting"] = "farthest"
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_tactical_type(b: String) -> void:
	var data := _fixture_creature()
	data["tactical_preferences"]["targeting"] = 3
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_aggro_type(b: String) -> void:
	var data := _fixture_creature()
	data["behavior"]["aggro_radius_px"] = "far"
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_aggro_float(b: String) -> void:
	var data := _fixture_creature()
	data["behavior"]["aggro_radius_px"] = 10.5
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_idle_type(b: String) -> void:
	var data := _fixture_creature()
	data["behavior"]["idle_behavior"] = 42
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_variant_level_type(b: String) -> void:
	var data := _fixture_creature()
	data["variants"][0]["level"] = "3"
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_variant_level_float(b: String) -> void:
	var data := _fixture_creature()
	data["variants"][0]["level"] = 2.5
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_trait_slug(b: String) -> void:
	var data := _fixture_creature()
	data["traits"] = ["Construct!"]
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_missing_sprite(b: String) -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(b.path_join("creatures/test_golem/sprites/idle.png")))

func _neg_wrong_sprite_size(b: String) -> void:
	_write_png(b.path_join("creatures/test_golem/sprites/idle.png"), 32, 32)

func _neg_corrupt_png(b: String) -> void:
	var file := FileAccess.open(b.path_join("creatures/test_golem/sprites/idle.png"), FileAccess.WRITE)
	file.store_buffer(PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13]))
	file.close()

func _neg_bad_rpg_ref(b: String) -> void:
	var data := _fixture_creature()
	data["rpg_ref"] = "monsters/bad id"
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_bad_sound_ref(b: String) -> void:
	var data := _fixture_creature()
	data["sounds"]["attack_ref"] = 42
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_bad_frame_size(b: String) -> void:
	var data := _fixture_creature()
	data["visuals"]["frame_size"] = {"width": 32, "height": 32}
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _neg_missing_visuals(b: String) -> void:
	var data := _fixture_creature()
	data.erase("visuals")
	_write_json(b.path_join("creatures/test_golem/creature.json"), data)

func _test_negative_cases() -> void:
	# Неизвестный id существа → unknown_ref.
	var base_unknown := _write_fixture()
	var registry_unknown = ContentRegistry.new()
	registry_unknown.configure(base_unknown, {})
	var adapter_unknown = CreatureContentAdapter.new()
	adapter_unknown.register(registry_unknown)
	registry_unknown.load_manifest()
	var unknown_result: Dictionary = adapter_unknown.load_creature(registry_unknown, "no_such")
	_check(not bool(unknown_result.get("ok", true)) and _has_code(unknown_result.get("errors", []), "unknown_ref"), "negative: unknown creature id -> unknown_ref")
	_expect_negative("future schema", Callable(self, "_neg_future_schema"), "schema_version_unsupported")
	_expect_negative("bad type", Callable(self, "_neg_bad_type"), "bad_type")
	_expect_negative("bad id", Callable(self, "_neg_bad_id"), "bad_id")
	_expect_negative("missing name", Callable(self, "_neg_missing_name"), "missing_field")
	_expect_negative("missing stats", Callable(self, "_neg_missing_stats"), "missing_field")
	_expect_negative("hp zero", Callable(self, "_neg_hp_zero"), "bad_value")
	_expect_negative("negative attack", Callable(self, "_neg_negative_attack"), "bad_value")
	_expect_negative("unknown stat key", Callable(self, "_neg_unknown_stat"), "unsupported_field")
	_expect_negative("duplicate ability", Callable(self, "_neg_duplicate_ability"), "duplicate_id")
	_expect_negative("bad ability type", Callable(self, "_neg_bad_ability_type"), "bad_type")
	_expect_negative("duplicate variant", Callable(self, "_neg_duplicate_variant"), "duplicate_id")
	_expect_negative("variant bad level", Callable(self, "_neg_variant_level"), "bad_value")
	_expect_negative("variant bad multiplier", Callable(self, "_neg_variant_multiplier"), "bad_value")
	_expect_negative("variant bad bool", Callable(self, "_neg_variant_bool"), "bad_type")
	_expect_negative("bad tactical preferences", Callable(self, "_neg_tactical"), "bad_type")
	_expect_negative("tactical preference non-string", Callable(self, "_neg_tactical_type"), "bad_type")
	_expect_negative("aggro radius non-number", Callable(self, "_neg_aggro_type"), "bad_type")
	_expect_negative("aggro radius fractional", Callable(self, "_neg_aggro_float"), "bad_value")
	_expect_negative("idle behavior non-string", Callable(self, "_neg_idle_type"), "bad_type")
	_expect_negative("variant level non-number", Callable(self, "_neg_variant_level_type"), "bad_type")
	_expect_negative("variant level fractional", Callable(self, "_neg_variant_level_float"), "bad_value")
	_expect_negative("bad trait slug", Callable(self, "_neg_trait_slug"), "bad_value")
	_expect_negative("missing sprite file", Callable(self, "_neg_missing_sprite"), "file_not_found")
	_expect_negative("wrong sprite size", Callable(self, "_neg_wrong_sprite_size"), "bad_value")
	_expect_negative("corrupt sprite png", Callable(self, "_neg_corrupt_png"), "bad_asset")
	_expect_negative("bad rpg_ref", Callable(self, "_neg_bad_rpg_ref"), "bad_ref")
	_expect_negative("bad sound ref", Callable(self, "_neg_bad_sound_ref"), "bad_ref")
	_expect_negative("frame size wrong", Callable(self, "_neg_bad_frame_size"), "bad_value")
	_expect_negative("missing visuals", Callable(self, "_neg_missing_visuals"), "missing_field")
	# Реестр вызывает kind-валидатор через validate_all.
	var base_validator := _write_fixture(Callable(self, "_neg_hp_zero"))
	var registry_v = ContentRegistry.new()
	registry_v.configure(base_validator, {})
	var adapter_v = CreatureContentAdapter.new()
	adapter_v.register(registry_v)
	_check(registry_v.load_manifest(), "validator: manifest")
	var registry_errors: Array = registry_v.validate_all()
	_check(_has_code(registry_errors, "bad_value"), "validator: registry.validate_all reports creature bad_value")
	var structured_ok := false
	for raw_error in registry_errors:
		if typeof(raw_error) == TYPE_DICTIONARY and String((raw_error as Dictionary).get("code", "")) == "bad_value":
			var entry: Dictionary = raw_error
			structured_ok = entry.has("kind") and entry.has("id") and entry.has("field") and entry.has("message") and entry.has("hint") and not String(entry.get("message", "")).is_empty()
			break
	_check(structured_ok, "validator: creature error structured with hint")

func _test_boundaries() -> void:
	for path in ["res://scripts/infrastructure/content/creature_content_loader.gd", "res://scripts/infrastructure/content/creature_content_adapter.gd"]:
		var source := FileAccess.get_file_as_string(path)
		_check(not source.is_empty(), "boundary: %s readable" % path)
		_check(source.contains("extends RefCounted"), "boundary: %s is RefCounted" % path)
	var loader_source := FileAccess.get_file_as_string("res://scripts/infrastructure/content/creature_content_loader.gd")
	for forbidden in ["GameSession", "TileMapLayer", "Camera2D", "CharacterBody2D", "get_tree", "OS.get_name"]:
		_check(not loader_source.contains(forbidden), "boundary: creature loader independent from %s" % forbidden)
