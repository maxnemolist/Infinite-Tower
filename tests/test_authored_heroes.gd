extends SceneTree

## Этап H1: авторские герои (эталонный комплект Магнуса) — контент, строгая
## валидация, ContentRegistry kind "heroes", настраиваемый стартовый пул,
## детерминированный выбор по seed, runtime-конвертация, save/load v2 и
## совместимость со старыми сохранениями. docs/AUTHORED_HEROES.md.

const AssetLibrary = preload("res://scripts/presentation/ui/asset_library.gd")
const AuthoredHeroAdapter = preload("res://scripts/infrastructure/content/authored_hero_adapter.gd")
const ContentRegistry = preload("res://scripts/infrastructure/content/content_registry.gd")
const GameSession = preload("res://scripts/application/game_session.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const HeroGenerator = preload("res://scripts/domain/heroes/hero_generator.gd")
const HeroGeneratorConfigLoader = preload("res://scripts/infrastructure/hero_generator_config_loader.gd")
const MemorySaveRepository = preload("res://tools/memory_save_repository.gd")
const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")
const SeedPolicy = preload("res://scripts/infrastructure/seed_policy.gd")

const REAL_BASE := "res://content"
const TEST_DIR := "user://authored_hero_tests"
const TEST_BASE := "user://authored_hero_tests/content"
const FILE_SAVE_PATH := "user://authored_hero_tests/save_v2.json"
const LEGACY_SAVE_PATH := "user://authored_hero_tests/legacy_save.json"

var _passed := 0
var _failed := 0
var _loader := HeroContentLoader.new()
var _catalogs: Dictionary = {}
var _originals: Dictionary = {}

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var catalog_loader = RpgCatalogLoader.new()
	_catalogs = catalog_loader.load_all()
	if _catalogs.is_empty():
		printerr("FAIL: RPG catalogs unavailable: %s" % catalog_loader.last_error)
		quit(1)
		return
	_test_real_content_and_registry()
	if not _prepare_fixture():
		printerr("FAIL: unable to prepare content fixture")
		quit(1)
		return
	_test_validation_clean_fixture()
	_test_validation_hero_json_errors()
	_test_validation_asset_errors()
	_test_validation_animation_errors()
	_test_validation_dialogue_audio_pool_errors()
	_test_validation_kind_orphans_and_paths()
	_test_registry_validator_integration()
	_test_starter_selection_and_configurable_pool()
	_test_export_like_runtime_and_pool_filtering()
	_test_train_resident_guard()
	_test_runtime_new_game_and_save_roundtrip()
	_test_legacy_saves_and_dev_tools()
	_test_h2_save_meta_and_old_h1_magnus_save()
	_test_authored_view_model()
	_remove_tree(TEST_DIR)
	print("\nAuthored heroes tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _has_code(errors: Array, code: String, kind: String = "") -> bool:
	for raw_error in errors:
		if typeof(raw_error) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw_error
		if String(entry.get("code", "")) != code:
			continue
		if kind.is_empty() or String(entry.get("kind", "")) == kind:
			return true
	return false

func _codes_summary(errors: Array) -> String:
	var parts: Array[String] = []
	for raw_error in errors:
		if typeof(raw_error) == TYPE_DICTIONARY:
			var entry: Dictionary = raw_error
			parts.append("%s@%s" % [String(entry.get("code", "")), String(entry.get("field", ""))])
	return ", ".join(parts)

# --- 1. Реальный контент и ContentRegistry ------------------------------------

func _test_real_content_and_registry() -> void:
	var registry = ContentRegistry.new()
	registry.configure(REAL_BASE, {})
	_check(registry.load_manifest(), "real content: manifest loads")
	var manifest_errors := registry.errors()
	_check(manifest_errors.is_empty(), "real content: manifest has no errors (%s)" % _codes_summary(manifest_errors))
	var adapter = AuthoredHeroAdapter.new()
	_check(adapter.register(registry), "real content: authored adapter registers kind validator")
	var ids: PackedStringArray = registry.list_ids("heroes")
	_check(ids.size() == 1 and String(ids[0]) == "magnus", "real content: heroes index lists magnus only (%s)" % str(ids))
	var entity: Dictionary = registry.get_entity("heroes", "magnus")
	_check(not entity.is_empty() and String(entity.get("id", "")) == "magnus", "real content: get_entity(heroes, magnus)")
	_check(String(entity.get("name", "")) == "Магнус" and String(entity.get("class", "")) == "Паладин", "real content: Magnus name/class")
	_check(String(entity.get("rarity", "")) == "SSR" and int(entity.get("stars", 0)) == 5, "real content: Magnus rarity SSR / 5 stars")
	_check(String(entity.get("element", "")) == "light" and (entity.get("roles", []) as Array) == ["tank", "support"], "real content: Magnus element/roles (light, tank/support)")
	_check(String((entity.get("rpg", {}) as Dictionary).get("race_id", "")) == "race_giff" and String((entity.get("rpg", {}) as Dictionary).get("class_id", "")) == "class_paladin", "real content: Magnus rpg giff paladin")
	var raw_hero_text := FileAccess.get_file_as_string(REAL_BASE + "/heroes/magnus/hero.json")
	_check(not raw_hero_text.contains("Магус") and not raw_hero_text.contains("class_magus") and not raw_hero_text.contains("spell_ray_of_frost") and not raw_hero_text.contains("ability_magus") and not raw_hero_text.contains("обуглен"), "real content: old H1 magus Magnus fully replaced in hero.json")
	for old_check_rel in ["animations/animations.json", "dialogue/introduction.json", "dialogue/personal_story.json"]:
		var rel_text := FileAccess.get_file_as_string(REAL_BASE + "/heroes/magnus/" + String(old_check_rel))
		_check(not rel_text.contains("Магус") and not rel_text.contains("class_magus") and not rel_text.contains("обуглен") and not rel_text.contains("переписчик") and not rel_text.contains("Чароборцев"), "real content: no old magus persona in %s" % String(old_check_rel))
	_check(FileAccess.file_exists(REAL_BASE + "/heroes/magnus/audio/effects/hammer_strike.wav") and FileAccess.file_exists(REAL_BASE + "/heroes/magnus/audio/effects/cast_light.wav"), "real content: hammer/light effects present")
	_check(not FileAccess.file_exists(REAL_BASE + "/heroes/magnus/audio/effects/blade_strike.wav") and not FileAccess.file_exists(REAL_BASE + "/heroes/magnus/audio/effects/cast_arcane.wav"), "real content: old blade/arcane effects removed")
	_check(FileAccess.file_exists(REAL_BASE + "/heroes/magnus/audio/voice/line_intro_01.wav") and FileAccess.file_exists(REAL_BASE + "/heroes/magnus/audio/voice/line_battle_01.wav") and FileAccess.file_exists(REAL_BASE + "/heroes/magnus/audio/voice/line_story_01.wav"), "real content: synthesized voice placeholders present")
	var full_art_path := REAL_BASE + "/heroes/magnus/identity/full_art.png"
	var full_art_image := Image.new()
	_check(full_art_image.load_png_from_buffer(FileAccess.get_file_as_bytes(full_art_path)) == OK and full_art_image.get_width() == 480 and full_art_image.get_height() == 519, "real content: full_art 480x519 derived from owner art")
	_check(FileAccess.file_exists("res://docs/art/magnus/identity/magnus_full_art.png") and FileAccess.file_exists("res://docs/art/magnus/hero.json") and FileAccess.file_exists("res://docs/art/magnus/concept/roster_concept.png"), "real content: owner concept pack preserved under docs/art/magnus")
	var biography := String((entity.get("identity", {}) as Dictionary).get("biography", ""))
	_check(biography.contains("Бывший страж торгового союза") and biography.contains("Гильдии Искателей") and biography.contains("семьёй"), "real content: owner biography preserved")
	var technique_names: Array = []
	for raw_tech in (entity.get("identity", {}) as Dictionary).get("starting_abilities", {}).get("signature_techniques", []):
		if typeof(raw_tech) == TYPE_DICTIONARY:
			technique_names.append("%s:%s" % [String((raw_tech as Dictionary).get("name", "")), String((raw_tech as Dictionary).get("id", ""))])
	_check(technique_names.has("Щит веры:spell_shield_of_faith") and technique_names.has("Праведный удар:spell_searing_smite") and technique_names.has("Аура стойкости:spell_aura_of_vitality"), "real content: owner signature techniques mapped (%s)" % str(technique_names))
	var quote_found := false
	for raw_line in (entity.get("behavior", {}) as Dictionary).get("battle_lines", []):
		if typeof(raw_line) == TYPE_DICTIONARY and String((raw_line as Dictionary).get("text", "")).contains("Пока я стою — мои спутники в безопасности. Так было, так будет."):
			quote_found = true
	_check(quote_found, "real content: owner quote present in battle_lines")
	_check(registry.errors().is_empty(), "real content: entity load has no errors (%s)" % _codes_summary(registry.errors()))
	registry.clear_errors()
	var all_errors: Array = registry.validate_all()
	_check(all_errors.is_empty(), "real content: validate_all passes for authored heroes (%s)" % _codes_summary(all_errors))
	var pool_errors: Array = adapter.validate_starter_pool(registry)
	_check(pool_errors.is_empty(), "real content: starter pool validation passes (%s)" % _codes_summary(pool_errors))
	var pool: Dictionary = registry.get_index("heroes", "starter_pool")
	var raw_pool_heroes: Variant = pool.get("heroes", [])
	_check(typeof(raw_pool_heroes) == TYPE_ARRAY and (raw_pool_heroes as Array).size() == 1 and String((raw_pool_heroes as Array)[0]) == "magnus", "real content: starter pool contains magnus")
	# Прямая валидация реальным загрузчиком.
	var direct_errors: Array = _loader.validate_authored_hero(REAL_BASE, "magnus", entity, _catalogs)
	_check(direct_errors.is_empty(), "real content: direct authored hero validation passes (%s)" % _codes_summary(direct_errors))
	var pool_read: Dictionary = _loader.read_authored_starter_pool(REAL_BASE)
	_check(bool(pool_read.get("ok", false)), "real content: starter pool file readable")

# --- 2. Фикстура ---------------------------------------------------------------

func _prepare_fixture() -> bool:
	_remove_tree(TEST_DIR)
	var err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_BASE))
	if err != OK and DirAccess.open(TEST_BASE) == null:
		return false
	if not _copy_tree(REAL_BASE + "/heroes", TEST_BASE + "/heroes"):
		return false
	# Этап 2A/2B: фикстура копирует актуальный пак контента (floors/environments/creatures),
	# чтобы validate_all() проверял реальный manifest.json (kinds: heroes, floors, environments, creatures).
	if not _copy_tree(REAL_BASE + "/floors", TEST_BASE + "/floors"):
		return false
	if not _copy_tree(REAL_BASE + "/environments", TEST_BASE + "/environments"):
		return false
	# Этап N3a: manifest.json перечисляет вид citizens — копируем и его индекс
	# (иначе validate_all() фикстуры не найдёт content/citizens/index.json).
	if not _copy_tree(REAL_BASE + "/citizens", TEST_BASE + "/citizens"):
		return false
	if not _copy_tree(REAL_BASE + "/creatures", TEST_BASE + "/creatures"):
		return false
	# manifest/index/starter_pool уже скопированы вместе с heroes; копируем manifest.json.
	var manifest_text := FileAccess.get_file_as_string(REAL_BASE + "/manifest.json")
	if not _write_text("manifest.json", manifest_text):
		return false
	var tracked := [
		"heroes/magnus/hero.json",
		"heroes/magnus/animations/animations.json",
		"heroes/magnus/dialogue/introduction.json",
		"heroes/magnus/dialogue/personal_story.json",
		"heroes/index.json",
		"heroes/starter_pool.json",
		"manifest.json",
	]
	for rel in tracked:
		_originals[rel] = FileAccess.get_file_as_bytes(TEST_BASE + "/" + String(rel))
	_originals["heroes/magnus/identity/portrait.png"] = FileAccess.get_file_as_bytes(TEST_BASE + "/heroes/magnus/identity/portrait.png")
	_originals["heroes/magnus/identity/full_art.png"] = FileAccess.get_file_as_bytes(TEST_BASE + "/heroes/magnus/identity/full_art.png")
	_originals["heroes/magnus/sprites/idle/000.png"] = FileAccess.get_file_as_bytes(TEST_BASE + "/heroes/magnus/sprites/idle/000.png")
	_originals["heroes/magnus/sprites/walk/002.png"] = FileAccess.get_file_as_bytes(TEST_BASE + "/heroes/magnus/sprites/walk/002.png")
	_originals["heroes/magnus/audio/voice/line_intro_01.wav"] = FileAccess.get_file_as_bytes(TEST_BASE + "/heroes/magnus/audio/voice/line_intro_01.wav")
	return true

func _copy_tree(src: String, dst: String) -> bool:
	var dir := DirAccess.open(src)
	if dir == null:
		return false
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dst)) != OK and DirAccess.open(dst) == null:
		return false
	dir.list_dir_begin()
	var entry_name := dir.get_next()
	while not entry_name.is_empty():
		if entry_name != "." and entry_name != ".." and not entry_name.ends_with(".import"):
			var src_path := src + "/" + entry_name
			var dst_path := dst + "/" + entry_name
			if dir.current_is_dir():
				if not _copy_tree(src_path, dst_path):
					dir.list_dir_end()
					return false
			else:
				var bytes := FileAccess.get_file_as_bytes(src_path)
				var out := FileAccess.open(dst_path, FileAccess.WRITE)
				if out == null:
					dir.list_dir_end()
					return false
				out.store_buffer(bytes)
				out.close()
		entry_name = dir.get_next()
	dir.list_dir_end()
	return true

func _remove_tree(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir != null:
		dir.list_dir_begin()
		var entry_name := dir.get_next()
		while not entry_name.is_empty():
			if entry_name != "." and entry_name != "..":
				var full := path + "/" + entry_name
				if dir.current_is_dir():
					_remove_tree(full)
				else:
					DirAccess.remove_absolute(ProjectSettings.globalize_path(full))
			entry_name = dir.get_next()
		dir.list_dir_end()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _write_text(rel_path: String, text: String) -> bool:
	return _write_bytes(rel_path, text.to_utf8_buffer())

func _write_bytes(rel_path: String, bytes: PackedByteArray) -> bool:
	var full := TEST_BASE + "/" + rel_path
	var dir_err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(full.get_base_dir()))
	if dir_err != OK and DirAccess.open(full.get_base_dir()) == null:
		return false
	var file := FileAccess.open(full, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(bytes)
	file.close()
	return true

func _restore(rel_path: String) -> void:
	var original: Variant = _originals.get(rel_path, null)
	if original == null:
		return
	_write_bytes(rel_path, original)

func _read_json(rel_path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(TEST_BASE + "/" + rel_path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

func _write_json(rel_path: String, data: Dictionary) -> void:
	_write_text(rel_path, JSON.stringify(data, "  ", false))

func _fixture_hero_errors() -> Array:
	var entity := _read_json("heroes/magnus/hero.json")
	return _loader.validate_authored_hero(TEST_BASE, "magnus", entity, _catalogs)

# --- 3. Валидация --------------------------------------------------------------

func _test_validation_clean_fixture() -> void:
	var errors := _fixture_hero_errors()
	_check(errors.is_empty(), "fixture: clean copy passes validation (%s)" % _codes_summary(errors))
	var registry = ContentRegistry.new()
	registry.configure(TEST_BASE, {})
	_check(registry.load_manifest(), "fixture: manifest loads")
	var adapter = AuthoredHeroAdapter.new()
	adapter.register(registry)
	var all_errors: Array = registry.validate_all()
	_check(all_errors.is_empty(), "fixture: registry validate_all clean (%s)" % _codes_summary(all_errors))

func _test_validation_hero_json_errors() -> void:
	var base := _read_json("heroes/magnus/hero.json")
	# unknown_field
	var data := base.duplicate(true)
	data["mystery_field"] = 1
	_write_json("heroes/magnus/hero.json", data)
	var errors := _fixture_hero_errors()
	_check(_has_code(errors, "unknown_field"), "validate: unknown top-level field rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/hero.json")
	# missing_field (title)
	data = base.duplicate(true)
	data.erase("title")
	_write_json("heroes/magnus/hero.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "missing_field"), "validate: missing title rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/hero.json")
	# id mismatch
	data = base.duplicate(true)
	data["id"] = "other_id"
	_write_json("heroes/magnus/hero.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "bad_id"), "validate: id mismatch rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/hero.json")
	# rarity
	data = base.duplicate(true)
	data["rarity"] = "UR"
	_write_json("heroes/magnus/hero.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "bad_type"), "validate: unsupported rarity rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/hero.json")
	# invalid rpg (unknown class)
	data = base.duplicate(true)
	data["rpg"]["class_id"] = "class_unknown_xyz"
	_write_json("heroes/magnus/hero.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "invalid_rpg"), "validate: unknown rpg class rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/hero.json")
	# class label mismatch
	data = base.duplicate(true)
	data["class"] = "Воин"
	_write_json("heroes/magnus/hero.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "class_label_mismatch"), "validate: class label must match RPG class name (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/hero.json")
	# invalid life
	data = base.duplicate(true)
	data["life"]["personality"]["traits"]["courage"] = 500
	_write_json("heroes/magnus/hero.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "invalid_life"), "validate: invalid life rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/hero.json")
	# missing authored personality bio
	data = base.duplicate(true)
	data["life"]["personality"]["bio"] = ""
	_write_json("heroes/magnus/hero.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "missing_authored_personality"), "validate: empty authored bio rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/hero.json")
	# starting abilities mismatch with rpg
	data = base.duplicate(true)
	var spells: Array = data["identity"]["starting_abilities"]["spells"]
	spells.pop_back()
	_write_json("heroes/magnus/hero.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "starting_abilities_mismatch"), "validate: starting spells must match rpg.known_spells (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/hero.json")
	# signature technique references unknown spell/ability id
	data = base.duplicate(true)
	data["identity"]["starting_abilities"]["signature_techniques"][0]["id"] = "ability_does_not_exist"
	_write_json("heroes/magnus/hero.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "unknown_ref"), "validate: unknown signature technique id rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/hero.json")
	# behavior bad activity
	data = base.duplicate(true)
	data["behavior"]["preferred_activities"] = ["dancing"]
	_write_json("heroes/magnus/hero.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "bad_value"), "validate: invalid preferred activity rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/hero.json")
	# appearance bad palette color
	data = base.duplicate(true)
	data["identity"]["appearance"]["palette"][0] = "red"
	_write_json("heroes/magnus/hero.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "bad_type"), "validate: invalid palette color rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/hero.json")
	# costumes non-array
	data = base.duplicate(true)
	data["costumes"] = "none"
	_write_json("heroes/magnus/hero.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "bad_type"), "validate: costumes must be array (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/hero.json")
	# H2: опциональные мета-поля stars/element/roles (обратная совместимость и валидация)
	data = base.duplicate(true)
	data.erase("stars")
	data.erase("element")
	data.erase("roles")
	_write_json("heroes/magnus/hero.json", data)
	_check(_fixture_hero_errors().is_empty(), "validate: stars/element/roles are optional (H1-compatible) (%s)" % _codes_summary(_fixture_hero_errors()))
	_restore("heroes/magnus/hero.json")
	for meta_case in [
		{"field": "stars", "value": 0, "code": "bad_value"},
		{"field": "stars", "value": 7, "code": "bad_value"},
		{"field": "stars", "value": "5", "code": "bad_value"},
		{"field": "element", "value": "poison", "code": "bad_value"},
		{"field": "element", "value": 3, "code": "bad_value"},
		{"field": "roles", "value": [], "code": "bad_value"},
		{"field": "roles", "value": ["tank", "berserk"], "code": "bad_value"},
		{"field": "roles", "value": ["tank", "tank"], "code": "duplicate_id"},
		{"field": "roles", "value": ["tank", "support", "damage", "control"], "code": "bad_value"},
	]:
		data = base.duplicate(true)
		data[String(meta_case["field"])] = meta_case["value"]
		_write_json("heroes/magnus/hero.json", data)
		errors = _fixture_hero_errors()
		_check(_has_code(errors, String(meta_case["code"])), "validate: %s=%s rejected (%s)" % [String(meta_case["field"]), str(meta_case["value"]), _codes_summary(errors)])
		_restore("heroes/magnus/hero.json")
	# H2: roles с пробелами проходят валидацию и нормализуются (trim) в runtime/view.
	data = base.duplicate(true)
	data["roles"] = [" tank ", " support"]
	_write_json("heroes/magnus/hero.json", data)
	_check(_fixture_hero_errors().is_empty(), "validate: roles with whitespace accepted (%s)" % _codes_summary(_fixture_hero_errors()))
	var spaced_entity := _read_json("heroes/magnus/hero.json")
	var spaced_runtime: Dictionary = _loader.authored_hero_to_runtime(spaced_entity, TEST_BASE, _catalogs)
	_check(bool(spaced_runtime.get("ok", false)) and (spaced_runtime.get("hero", {}) as Dictionary).get("roles", []) == ["tank", "support"], "validate: runtime roles normalized (trim) (%s)" % str((spaced_runtime.get("hero", {}) as Dictionary).get("roles", [])))
	var spaced_view: Dictionary = _loader.build_authored_hero_view(spaced_entity, TEST_BASE)
	_check(spaced_view.get("roles", []) == ["tank", "support"], "validate: view roles normalized (trim) (%s)" % str(spaced_view.get("roles", [])))
	_restore("heroes/magnus/hero.json")
	# roles: 3 роли допустимы, нестроковый элемент отклоняется
	data = base.duplicate(true)
	data["roles"] = ["tank", "support", "control"]
	_write_json("heroes/magnus/hero.json", data)
	_check(_fixture_hero_errors().is_empty(), "validate: three roles accepted (%s)" % _codes_summary(_fixture_hero_errors()))
	_restore("heroes/magnus/hero.json")
	data = base.duplicate(true)
	data["roles"] = ["tank", 5]
	_write_json("heroes/magnus/hero.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "bad_value"), "validate: non-string role rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/hero.json")
	_check(_fixture_hero_errors().is_empty(), "validate: hero.json restored clean")

func _test_validation_asset_errors() -> void:
	# wrong PNG size
	var small := Image.create(10, 10, false, Image.FORMAT_RGBA8)
	small.fill(Color(0, 0, 0, 0))
	_write_bytes("heroes/magnus/identity/portrait.png", small.save_png_to_buffer())
	var errors := _fixture_hero_errors()
	_check(_has_code(errors, "bad_asset_size"), "assets: wrong portrait size rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/identity/portrait.png")
	# corrupt PNG
	_write_text("heroes/magnus/identity/portrait.png", "not a png")
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "invalid_png"), "assets: corrupt PNG rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/identity/portrait.png")
	# missing PNG
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_BASE + "/heroes/magnus/identity/portrait.png"))
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "missing_asset"), "assets: missing portrait PNG rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/identity/portrait.png")
	# opaque background PNG (no transparency) -> alpha check
	var opaque := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	opaque.fill(Color(1, 0, 0, 1))
	_write_bytes("heroes/magnus/identity/portrait.png", opaque.save_png_to_buffer())
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "bad_asset_alpha"), "assets: PNG without transparent background rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/identity/portrait.png")
	# wrong identity path in hero.json
	var data := _read_json("heroes/magnus/hero.json")
	data["assets"]["identity"]["portrait"] = "identity/other.png"
	_write_json("heroes/magnus/hero.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "bad_value"), "assets: non-standard identity path rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/hero.json")
	# H2: full_art — гибкий размер 128..1024 и пропорции 0.5..2.0
	var too_small := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	too_small.fill(Color(0, 0, 0, 0))
	too_small.set_pixel(32, 32, Color(1, 1, 1, 1))
	_write_bytes("heroes/magnus/identity/full_art.png", too_small.save_png_to_buffer())
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "bad_asset_size"), "assets: too small full_art rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/identity/full_art.png")
	var bad_aspect := Image.create(128, 400, false, Image.FORMAT_RGBA8)
	bad_aspect.fill(Color(0, 0, 0, 0))
	bad_aspect.set_pixel(64, 200, Color(1, 1, 1, 1))
	_write_bytes("heroes/magnus/identity/full_art.png", bad_aspect.save_png_to_buffer())
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "bad_asset_size"), "assets: full_art bad aspect rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/identity/full_art.png")
	var square_full := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	square_full.fill(Color(0, 0, 0, 0))
	square_full.set_pixel(128, 128, Color(1, 1, 1, 1))
	_write_bytes("heroes/magnus/identity/full_art.png", square_full.save_png_to_buffer())
	errors = _fixture_hero_errors()
	_check(errors.is_empty(), "assets: flexible full_art 256x256 accepted (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/identity/full_art.png")
	var opaque_full := Image.create(480, 519, false, Image.FORMAT_RGBA8)
	opaque_full.fill(Color(1, 0, 0, 1))
	_write_bytes("heroes/magnus/identity/full_art.png", opaque_full.save_png_to_buffer())
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "bad_asset_alpha"), "assets: opaque full_art rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/identity/full_art.png")
	# Границы гибкого full_art: 128x128, 128x192 (H1), 1024x1024, аспект 0.5 — допустимы.
	for size_case in [Vector2i(128, 128), Vector2i(128, 192), Vector2i(1024, 1024), Vector2i(128, 256)]:
		var edge_image := _transparent_probe_image(size_case.x, size_case.y)
		_write_bytes("heroes/magnus/identity/full_art.png", edge_image.save_png_to_buffer())
		errors = _fixture_hero_errors()
		_check(errors.is_empty(), "assets: full_art %dx%d accepted (%s)" % [size_case.x, size_case.y, _codes_summary(errors)])
		_restore("heroes/magnus/identity/full_art.png")
	# За пределами: 1025x1025 и аспект < 0.5 (128x257) — отклоняются.
	for bad_size in [Vector2i(1025, 1025), Vector2i(128, 257)]:
		var bad_image := _transparent_probe_image(bad_size.x, bad_size.y)
		_write_bytes("heroes/magnus/identity/full_art.png", bad_image.save_png_to_buffer())
		errors = _fixture_hero_errors()
		_check(_has_code(errors, "bad_asset_size"), "assets: full_art %dx%d rejected (%s)" % [bad_size.x, bad_size.y, _codes_summary(errors)])
		_restore("heroes/magnus/identity/full_art.png")
	# Повреждённый PNG (подменён IHDR без пересчёта CRC): декодер падает на CRC/сигнатуре —
	# проверяется ветка invalid_png «Не удалось декодировать PNG» (ветка несовпадения
	# decoded/IHDR в _validate_png закрыта код-ревью: валидно декодируемый PNG с иным
	# размером, чем в IHDR, стандартным PNG-энкодером не строится).
	var corrupt_bytes := FileAccess.get_file_as_bytes(TEST_BASE + "/heroes/magnus/identity/full_art.png")
	if corrupt_bytes.size() > 24:
		corrupt_bytes[19] = int(corrupt_bytes[19]) ^ 0x01
		_write_bytes("heroes/magnus/identity/full_art.png", corrupt_bytes)
		errors = _fixture_hero_errors()
		_check(_has_code(errors, "invalid_png"), "assets: corrupt IHDR (CRC) full_art rejected (%s)" % _codes_summary(errors))
		_restore("heroes/magnus/identity/full_art.png")
	_check(_fixture_hero_errors().is_empty(), "assets: restored clean")

func _test_validation_animation_errors() -> void:
	var base := _read_json("heroes/magnus/animations/animations.json")
	# fps 0
	var data := base.duplicate(true)
	data["animations"]["idle"]["fps"] = 0
	_write_json("heroes/magnus/animations/animations.json", data)
	var errors := _fixture_hero_errors()
	_check(_has_code(errors, "bad_value"), "animations: fps=0 rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/animations/animations.json")
	# wrong loop for attack
	data = base.duplicate(true)
	data["animations"]["attack"]["loop"] = true
	_write_json("heroes/magnus/animations/animations.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "bad_loop"), "animations: attack loop=true rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/animations/animations.json")
	# too few frames for attack (remove last frame from manifest)
	data = base.duplicate(true)
	data["animations"]["attack"]["frames"].pop_back()
	_write_json("heroes/magnus/animations/animations.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "bad_value"), "animations: too few attack frames rejected (%s)" % _codes_summary(errors))
	_check(_has_code(errors, "orphan_frame"), "animations: unreferenced frame reported (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/animations/animations.json")
	# missing animation entry
	data = base.duplicate(true)
	data["animations"].erase("death")
	_write_json("heroes/magnus/animations/animations.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "missing_field"), "animations: missing death animation rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/animations/animations.json")
	# unknown animation
	data = base.duplicate(true)
	data["animations"]["jump"] = {"fps": 8, "loop": true, "frames": []}
	_write_json("heroes/magnus/animations/animations.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "unknown_animation"), "animations: unknown animation rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/animations/animations.json")
	# wrong anchor
	data = base.duplicate(true)
	data["anchor"] = {"x": 0, "y": 0}
	_write_json("heroes/magnus/animations/animations.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "bad_value"), "animations: non-standard anchor rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/animations/animations.json")
	# event frame out of range
	data = base.duplicate(true)
	data["animations"]["attack"]["events"][0]["frame"] = 99
	_write_json("heroes/magnus/animations/animations.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "bad_value"), "animations: out-of-range event frame rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/animations/animations.json")
	# non-sequential frame path
	data = base.duplicate(true)
	data["animations"]["idle"]["frames"][1] = "sprites/idle/005.png"
	_write_json("heroes/magnus/animations/animations.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "bad_value"), "animations: non-sequential frame name rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/animations/animations.json")
	# wrong hero_id in manifest
	data = base.duplicate(true)
	data["hero_id"] = "someone_else"
	_write_json("heroes/magnus/animations/animations.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "bad_id"), "animations: hero_id mismatch rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/animations/animations.json")
	# missing frame file
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_BASE + "/heroes/magnus/sprites/walk/002.png"))
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "missing_asset"), "animations: missing frame PNG rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/sprites/walk/002.png")
	# orphan extra frame
	_write_bytes("heroes/magnus/sprites/idle/004.png", _originals["heroes/magnus/sprites/idle/000.png"])
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "orphan_frame"), "animations: extra idle frame rejected (%s)" % _codes_summary(errors))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_BASE + "/heroes/magnus/sprites/idle/004.png"))
	_check(_fixture_hero_errors().is_empty(), "animations: restored clean")

func _test_validation_dialogue_audio_pool_errors() -> void:
	# dialogue: empty lines
	var base := _read_json("heroes/magnus/dialogue/introduction.json")
	var data := base.duplicate(true)
	data["lines"] = []
	_write_json("heroes/magnus/dialogue/introduction.json", data)
	var errors := _fixture_hero_errors()
	_check(_has_code(errors, "bad_value"), "dialogue: empty lines rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/dialogue/introduction.json")
	# dialogue: wrong hero_id
	data = base.duplicate(true)
	data["hero_id"] = "wrong"
	_write_json("heroes/magnus/dialogue/introduction.json", data)
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "bad_id"), "dialogue: hero_id mismatch rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/dialogue/introduction.json")
	# dialogue: missing file
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_BASE + "/heroes/magnus/dialogue/personal_story.json"))
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "file_not_found"), "dialogue: missing personal_story rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/dialogue/personal_story.json")
	# audio: corrupt wav
	_write_text("heroes/magnus/audio/voice/line_intro_01.wav", "XXXXnot a wav")
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "invalid_audio"), "audio: corrupt WAV rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/audio/voice/line_intro_01.wav")
	_check(_fixture_hero_errors().is_empty(), "dialogue/audio: restored clean")
	# starter pool errors
	var pool_base := _read_json("heroes/starter_pool.json")
	for case in [
		{"name": "empty", "pool": {"schema_version": 1, "kind": "starter_pool", "heroes": []}, "code": "empty_list"},
		{"name": "duplicate", "pool": {"schema_version": 1, "kind": "starter_pool", "heroes": ["magnus", "magnus"]}, "code": "duplicate_id"},
		{"name": "unknown_ref", "pool": {"schema_version": 1, "kind": "starter_pool", "heroes": ["ghost"]}, "code": "unknown_ref"},
		{"name": "bad_id", "pool": {"schema_version": 1, "kind": "starter_pool", "heroes": ["Bad-Id"]}, "code": "bad_id"},
		{"name": "bad kind", "pool": {"schema_version": 1, "kind": "other", "heroes": ["magnus"]}, "code": "bad_type"},
		{"name": "bad schema", "pool": {"schema_version": 2, "heroes": ["magnus"]}, "code": "schema_version_unsupported"},
	]:
		_write_json("heroes/starter_pool.json", case["pool"])
		var registry = ContentRegistry.new()
		registry.configure(TEST_BASE, {})
		registry.load_manifest()
		var adapter = AuthoredHeroAdapter.new()
		adapter.register(registry)
		var pool_errors: Array = adapter.validate_starter_pool(registry)
		_check(_has_code(pool_errors, String(case["code"])), "starter pool: %s rejected (%s)" % [String(case["name"]), _codes_summary(pool_errors)])
	_write_json("heroes/starter_pool.json", pool_base)
	var registry_ok = ContentRegistry.new()
	registry_ok.configure(TEST_BASE, {})
	registry_ok.load_manifest()
	var adapter_ok = AuthoredHeroAdapter.new()
	adapter_ok.register(registry_ok)
	_check(adapter_ok.validate_starter_pool(registry_ok).is_empty(), "starter pool: restored clean")

func _test_validation_kind_orphans_and_paths() -> void:
	# kind обязателен в hero.json
	var base := _read_json("heroes/magnus/hero.json")
	var data := base.duplicate(true)
	data.erase("kind")
	_write_json("heroes/magnus/hero.json", data)
	var errors := _fixture_hero_errors()
	_check(_has_code(errors, "missing_field"), "validate: hero.json without kind rejected (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/hero.json")
	# kind обязателен в starter_pool.json
	var pool_base := _read_json("heroes/starter_pool.json")
	var pool := pool_base.duplicate(true)
	pool.erase("kind")
	_write_json("heroes/starter_pool.json", pool)
	var registry = ContentRegistry.new()
	registry.configure(TEST_BASE, {})
	registry.load_manifest()
	var adapter = AuthoredHeroAdapter.new()
	adapter.register(registry)
	var pool_errors: Array = adapter.validate_starter_pool(registry)
	_check(_has_code(pool_errors, "missing_field"), "starter pool: missing kind rejected (%s)" % _codes_summary(pool_errors))
	_restore("heroes/starter_pool.json")
	# лишний PNG в identity/
	_write_bytes("heroes/magnus/identity/extra.png", _originals["heroes/magnus/identity/portrait.png"])
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "orphan_asset"), "assets: extra identity PNG rejected (%s)" % _codes_summary(errors))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_BASE + "/heroes/magnus/identity/extra.png"))
	# лишний файл в корне героя / animations
	_write_text("heroes/magnus/readme.txt", "x")
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "orphan_asset"), "assets: extra root file rejected (%s)" % _codes_summary(errors))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_BASE + "/heroes/magnus/readme.txt"))
	_write_text("heroes/magnus/animations/extra.json", "{}")
	errors = _fixture_hero_errors()
	_check(_has_code(errors, "orphan_asset"), "assets: extra animations file rejected (%s)" % _codes_summary(errors))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_BASE + "/heroes/magnus/animations/extra.json"))
	# безопасность путей view-модели: небезопасные пути не попадают в view
	var entity := _read_json("heroes/magnus/hero.json")
	entity["assets"]["identity"]["portrait"] = "../escape.png"
	var view: Dictionary = _loader.build_authored_hero_view(entity, TEST_BASE)
	var identity_view: Dictionary = view.get("identity", {})
	_check(not identity_view.has("portrait") and identity_view.has("icon"), "view: unsafe identity path filtered out")
	_check(_loader.resolve_authored_asset_path(TEST_BASE, "magnus", "/abs.png") == "", "paths: leading slash rejected")
	_check(_loader.resolve_authored_asset_path(TEST_BASE, "magnus", "../escape.png") == "", "paths: traversal rejected")
	_check(_loader.resolve_authored_asset_path(TEST_BASE, "magnus", "identity/portrait.png").ends_with("heroes/magnus/identity/portrait.png"), "paths: safe relative path resolved")
	var asset_library = AssetLibrary.new()
	_check(asset_library.texture_from_path("../x.png") == null, "asset library: traversal path rejected")
	_check(asset_library.texture_from_path("/abs.png") == null, "asset library: absolute path rejected")
	_check(asset_library.texture_from_path("res://content/heroes/magnus/identity/portrait.png") != null, "asset library: safe content path loads")
	_check(_fixture_hero_errors().is_empty(), "kind/orphans: restored clean")

func _transparent_probe_image(width: int, height: int) -> Image:
	var img := Image.create(width, height, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	img.set_pixel(width / 2, height / 2, Color(1, 1, 1, 1))
	return img

func _write_text_at(base_dir: String, rel_path: String, text: String) -> bool:
	var full := base_dir + "/" + rel_path
	var dir_err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(full.get_base_dir()))
	if dir_err != OK and DirAccess.open(full.get_base_dir()) == null:
		return false
	var file := FileAccess.open(full, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.close()
	return true

func _copy_json_only_content(dst_base: String) -> bool:
	var rels := [
		"manifest.json",
		"heroes/index.json",
		"heroes/starter_pool.json",
		"heroes/magnus/hero.json",
		"heroes/magnus/animations/animations.json",
		"heroes/magnus/dialogue/introduction.json",
		"heroes/magnus/dialogue/personal_story.json",
	]
	for rel in rels:
		var bytes := FileAccess.get_file_as_bytes(TEST_BASE + "/" + String(rel))
		if bytes.is_empty():
			return false
		var full := dst_base + "/" + String(rel)
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(full.get_base_dir()))
		var file := FileAccess.open(full, FileAccess.WRITE)
		if file == null:
			return false
		file.store_buffer(bytes)
		file.close()
	return true

func _test_export_like_runtime_and_pool_filtering() -> void:
	# Имитация экспортированной сборки: в PCK нет исходных PNG/WAV (они
	# упакованы импортированными ресурсами), есть только JSON контента.
	# Runtime-конвертация не должна зависеть от файлового I/O по бинарям.
	var base := TEST_DIR + "/export_like_content"
	_remove_tree(base)
	_check(_copy_json_only_content(base), "export-like: JSON-only content copied")
	_write_text_at(base, "heroes/starter_pool.json", JSON.stringify({
		"schema_version": 1,
		"kind": "starter_pool",
		"heroes": ["ghost_hero", "magnus", "magnus"],
	}))
	var session = GameSession.new("", MemorySaveRepository.new())
	session.content_registry.configure(base, {})
	session.new_game_seed = 424242
	session.load_or_create()
	_check(session.heroes.size() == 1 and String(session.heroes[0].get("id", "")) == "magnus", "export-like: new game creates authored Magnus without raw PNG/WAV (%s)" % (String(session.heroes[0].get("id", "")) if session.heroes.size() == 1 else "no hero"))
	if session.heroes.size() == 1:
		_check(String(session.heroes[0].get("content_source", "")) == "authored", "export-like: runtime hero marked authored")
		_check((session.heroes[0].get("rpg", {}) as Dictionary).get("class_id", "") == "class_paladin", "export-like: rpg profile normalized")
	_check(session.get_authored_starter_pool_ids() == ["magnus"], "pool runtime: unknown and duplicate ids filtered (%s)" % str(session.get_authored_starter_pool_ids()))
	var view: Dictionary = session.get_authored_hero_view("magnus")
	_check(bool(view.get("available", false)), "export-like: view available from JSON without raw binaries")
	_check((view.get("animations", {}) as Dictionary).size() == 6, "export-like: animation manifest parsed from JSON")
	_check(String((view.get("identity", {}) as Dictionary).get("portrait", "")).ends_with("heroes/magnus/identity/portrait.png"), "export-like: identity path resolved")
	var registry = ContentRegistry.new()
	registry.configure(base, {})
	registry.load_manifest()
	var adapter = AuthoredHeroAdapter.new()
	adapter.register(registry)
	var errors: Array = registry.validate_all()
	_check(_has_code(errors, "missing_asset"), "export-like: full validator still reports missing raw assets (%s)" % _codes_summary(errors))
	_remove_tree(base)

func _test_train_resident_guard() -> void:
	# Новая игра с авторским ростером: тренировка обывателя в сгенерированного
	# героя заблокирована до решения владельца (authored_roster_only).
	var authored = _new_session(424242)
	authored.floor_number = 6
	_check(not authored.is_guild_locked(), "train guard: authored session unlocked after floor 5")
	var authored_result: Dictionary = authored.train_resident_class("civ_missing")
	_check(String(authored_result.get("reason", "")) == "authored_roster_only", "train guard: authored roster blocks procedural hero (%s)" % String(authored_result.get("reason", "")))
	# Legacy-сейв без авторских героев сохраняет прежнее поведение (совместимость).
	_remove_tree(TEST_DIR + "/legacy_train.json")
	var manager = SaveManagerScript.new(TEST_DIR + "/legacy_train.json")
	_check(manager.save_game({"heroes": _loader.load_starting_party(), "reserve": [], "floor": 1, "gold": 5000}), "train guard: legacy save written")
	var legacy = GameSession.new(TEST_DIR + "/legacy_train.json")
	legacy.load_or_create()
	_check(not legacy.is_guild_locked(), "train guard: legacy session unlocked")
	var legacy_result: Dictionary = legacy.train_resident_class("civ_missing")
	_check(String(legacy_result.get("reason", "")) == "resident_not_found", "train guard: legacy session not blocked by authored guard (%s)" % String(legacy_result.get("reason", "")))
	_remove_tree(TEST_DIR + "/legacy_train.json")
	# Fallback-старт новой игры (каталоги недоступны) тоже считается авторским
	# новым стартом и не должен открывать генерацию в ростер.
	var fallback_session = GameSession.new("", MemorySaveRepository.new())
	fallback_session.new_game_seed = 777
	fallback_session._rpg_loader = FailingCatalogLoader.new()
	fallback_session.load_or_create()
	fallback_session.floor_number = 6
	_check(String(fallback_session.heroes[0].get("content_source", "")) == "authored_fallback", "train guard: fallback starter marked authored_fallback")
	_check(not fallback_session.is_guild_locked(), "train guard: fallback session unlocked at floor 6")
	var fallback_result: Dictionary = fallback_session.train_resident_class("civ_missing")
	_check(String(fallback_result.get("reason", "")) == "authored_roster_only", "train guard: fallback authored start blocks procedural hero (%s)" % String(fallback_result.get("reason", "")))

func _test_registry_validator_integration() -> void:
	var registry = ContentRegistry.new()
	var adapter = AuthoredHeroAdapter.new()
	adapter.register(registry)
	registry.configure(TEST_BASE, {})
	_check(registry.load_manifest(), "registry: manifest loads")
	_check(registry.validate_all().is_empty(), "registry: clean fixture validate_all empty")
	# ломаем hero.json -> validate_all отдаёт структурированную ошибку валидатора kind heroes
	var data := _read_json("heroes/magnus/hero.json")
	data.erase("title")
	_write_json("heroes/magnus/hero.json", data)
	registry.configure(TEST_BASE, {})
	registry.load_manifest()
	var errors: Array = registry.validate_all()
	_check(_has_code(errors, "missing_field", "heroes"), "registry: authored validator errors flow into validate_all (%s)" % _codes_summary(errors))
	_restore("heroes/magnus/hero.json")
	# глобальная уникальность id: коллизия с другим видом.
	# Этап 2B: реальный content/creatures/index.json копируется в фикстуру —
	# сохраняем и восстанавливаем его (раньше каталога creatures в фикстуре не было).
	var creatures_index_backup := FileAccess.get_file_as_bytes(TEST_BASE + "/creatures/index.json")
	_write_json("creatures/index.json", {"schema_version": 1, "kind": "creatures", "ids": ["magnus"]})
	_write_json("creatures/magnus.json", {"schema_version": 1, "id": "magnus", "name": "Дубль"})
	registry.configure(TEST_BASE, {})
	registry.load_manifest()
	errors = registry.validate_all()
	_check(_has_code(errors, "duplicate_global_id"), "registry: global duplicate id detected (%s)" % _codes_summary(errors))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_BASE + "/creatures/magnus.json"))
	_write_bytes("creatures/index.json", creatures_index_backup)
	# нестандартный путь сущности в индексе
	var index_base := _read_json("heroes/index.json")
	var hero_bytes := FileAccess.get_file_as_bytes(TEST_BASE + "/heroes/magnus/hero.json")
	_write_bytes("heroes/magnus/hero_copy.json", hero_bytes)
	var bad_index := index_base.duplicate(true)
	bad_index["entries"][0]["path"] = "heroes/magnus/hero_copy.json"
	_write_json("heroes/index.json", bad_index)
	registry.configure(TEST_BASE, {})
	registry.load_manifest()
	errors = registry.validate_all()
	_check(_has_code(errors, "bad_entity_path"), "registry: non-standard entity path rejected (%s)" % _codes_summary(errors))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_BASE + "/heroes/magnus/hero_copy.json"))
	_restore("heroes/index.json")
	registry.configure(TEST_BASE, {})
	registry.load_manifest()
	_check(registry.validate_all().is_empty(), "registry: restored clean")

# --- 4. Стартовый пул и выбор по seed -----------------------------------------

func _test_starter_selection_and_configurable_pool() -> void:
	_check(_loader.select_starter_hero_id([], 1) == "", "seed select: empty pool -> empty")
	_check(_loader.select_starter_hero_id(["magnus"], 12345) == "magnus", "seed select: single pool -> that hero")
	_check(_loader.select_starter_hero_id(["magnus"], 0) == "magnus", "seed select: single pool with zero seed")
	var pool2 := ["magnus", "other_hero"]
	_check(_loader.select_starter_hero_id(pool2, 7) == _loader.select_starter_hero_id(pool2, 7), "seed select: same seed deterministic")
	var seen := {}
	for seed_value in range(1, 65):
		seen[_loader.select_starter_hero_id(pool2, seed_value)] = true
	_check(seen.size() == 2, "seed select: different seeds pick both heroes (%s)" % str(seen.keys()))
	_check(SeedPolicy.starter_pool_index(42, 1) == 0, "seed policy: pool size 1 -> index 0")
	_check(SeedPolicy.starter_pool_index(42, 2) == SeedPolicy.starter_pool_index(42, 2), "seed policy: deterministic")
	# Настраиваемый пул из 2 авторских героев: второй герой — копия комплекта с другим id.
	if not _copy_tree(TEST_BASE + "/heroes/magnus", TEST_BASE + "/heroes/magnus_alt"):
		_check(false, "config pool: unable to copy alt hero")
		return
	var alt_hero := _read_json("heroes/magnus_alt/hero.json")
	alt_hero["id"] = "magnus_alt"
	alt_hero["name"] = "Магнус из второго пула"
	_write_json("heroes/magnus_alt/hero.json", alt_hero)
	var alt_anim := _read_json("heroes/magnus_alt/animations/animations.json")
	alt_anim["hero_id"] = "magnus_alt"
	_write_json("heroes/magnus_alt/animations/animations.json", alt_anim)
	for dialogue_rel in ["heroes/magnus_alt/dialogue/introduction.json", "heroes/magnus_alt/dialogue/personal_story.json"]:
		var dialogue_data := _read_json(dialogue_rel)
		dialogue_data["hero_id"] = "magnus_alt"
		_write_json(dialogue_rel, dialogue_data)
	var index_base := _read_json("heroes/index.json")
	index_base["entries"].append({"id": "magnus_alt", "path": "heroes/magnus_alt/hero.json"})
	_write_json("heroes/index.json", index_base)
	_write_json("heroes/starter_pool.json", {"schema_version": 1, "kind": "starter_pool", "heroes": ["magnus", "magnus_alt"]})
	var registry = ContentRegistry.new()
	registry.configure(TEST_BASE, {})
	registry.load_manifest()
	var adapter = AuthoredHeroAdapter.new()
	adapter.register(registry)
	_check(registry.validate_all().is_empty(), "config pool: two heroes validate clean (%s)" % _codes_summary(registry.validate_all()))
	_check(adapter.validate_starter_pool(registry).is_empty(), "config pool: two-hero pool valid")
	# Находим seed'а, дающих разные индексы пула.
	var seed_a := 0
	var seed_b := 0
	for seed_value in range(1, 65):
		if SeedPolicy.starter_pool_index(seed_value, 2) == 0 and seed_a == 0:
			seed_a = seed_value
		if SeedPolicy.starter_pool_index(seed_value, 2) == 1 and seed_b == 0:
			seed_b = seed_value
		if seed_a != 0 and seed_b != 0:
			break
	_check(seed_a != 0 and seed_b != 0, "config pool: seeds for both indices found")
	if seed_a == 0 or seed_b == 0:
		return
	var session_a := GameSession.new("", MemorySaveRepository.new())
	session_a.content_registry.configure(TEST_BASE, {})
	session_a.new_game_seed = seed_a
	session_a.load_or_create()
	var session_b := GameSession.new("", MemorySaveRepository.new())
	session_b.content_registry.configure(TEST_BASE, {})
	session_b.new_game_seed = seed_b
	session_b.load_or_create()
	var picked_a := String(session_a.heroes[0].get("id", "")) if session_a.heroes.size() == 1 else "<none>"
	var picked_b := String(session_b.heroes[0].get("id", "")) if session_b.heroes.size() == 1 else "<none>"
	_check(session_a.heroes.size() == 1 and picked_a == "magnus", "config pool: seed A picks magnus (%s)" % picked_a)
	_check(session_b.heroes.size() == 1 and picked_b == "magnus_alt", "config pool: seed B picks magnus_alt (%s)" % picked_b)
	if session_b.heroes.size() == 1:
		_check(String(session_b.heroes[0].get("name", "")) == "Магнус из второго пула", "config pool: selected hero uses its own authored data")
		_check(session_b.starter_seed == seed_b and session_b.solo_start, "config pool: seed stored and solo start kept")
		_check(not (session_b.heroes[0] as Dictionary).has("generation_seed"), "config pool: authored hero is not procedurally generated")
	# Возвращаем пул из одного Магнуса и индекс.
	_restore("heroes/starter_pool.json")
	_restore("heroes/index.json")
	_remove_tree(TEST_BASE + "/heroes/magnus_alt")

# --- 5. Runtime новой игры, сохранение/загрузка --------------------------------

func _new_session(seed_value: int) -> GameSession:
	var session = GameSession.new("", MemorySaveRepository.new())
	session.new_game_seed = seed_value
	session.load_or_create()
	return session

func _test_runtime_new_game_and_save_roundtrip() -> void:
	_remove_tree(FILE_SAVE_PATH)
	var session := _new_session(424242)
	_check(session.heroes.size() == 1, "runtime: new game creates exactly one hero")
	_check(session.reserve.is_empty() and session.solo_start and session.starter_seed == 424242, "runtime: solo start flags and seed")
	_check(session.is_guild_locked() and session.floor_number == 1 and session.gold == 100, "runtime: new game gating and defaults")
	if session.heroes.size() != 1:
		return
	var hero: Dictionary = session.heroes[0]
	_check(String(hero.get("id", "")) == "magnus", "runtime: starter is authored Magnus (%s)" % String(hero.get("id", "")))
	_check(String(hero.get("name", "")) == "Магнус" and String(hero.get("class", "")) == "Паладин" and String(hero.get("rarity", "")) == "SSR", "runtime: Magnus identity fields")
	_check(String(hero.get("title", "")) == "Щит новой семьи", "runtime: authored title kept in runtime record")
	_check(String(hero.get("content_source", "")) == "authored", "runtime: content_source marks authored hero")
	_check(not hero.has("generation_seed"), "runtime: no generation_seed on authored hero")
	_check(int(hero.get("level", 0)) == 1 and int(hero.get("xp", -1)) == 0, "runtime: level 1 and xp 0")
	_check(int(hero.get("hp", 0)) == int(hero.get("max_hp", -1)) and int(hero.get("max_hp", 0)) == 165, "runtime: full hp from hero.json")
	_check(int(hero.get("attack", 0)) == 21 and int(hero.get("defense", 0)) == 4, "runtime: attack/defense from hero.json")
	_check(int(hero.get("stars", 0)) == 5 and String(hero.get("element", "")) == "light" and (hero.get("roles", []) as Array) == ["tank", "support"], "runtime: optional stars/element/roles mapped")
	var rpg: Dictionary = hero.get("rpg", {})
	_check(String(rpg.get("class_id", "")) == "class_paladin" and String(rpg.get("race_id", "")) == "race_giff", "runtime: rpg class/race")
	_check(String(rpg.get("subclass_id", "")) == "subclass_paladin_devotion", "runtime: rpg subclass")
	_check((rpg.get("known_spells", []) as Array).has("spell_shield_of_faith") and (rpg.get("known_spells", []) as Array).has("spell_searing_smite") and (rpg.get("abilities", []) as Array).is_empty(), "runtime: rpg spells/abilities from authored set")
	var life: Dictionary = hero.get("life", {})
	var bio := String((life.get("personality", {}) as Dictionary).get("bio", ""))
	_check(bio.contains("гифф") and bio.contains("торгового союза"), "runtime: authored personality bio loaded (%s)" % bio.left(40))
	_check((life.get("goals", []) as Array).size() == 3, "runtime: authored goals loaded")
	var appearance: Dictionary = hero.get("appearance", {})
	_check(int(appearance.get("height_cm", 0)) == 212 and String(appearance.get("hair", "")).contains("грива"), "runtime: appearance mapped for SaveManager")
	# Детерминизм по seed: тот же seed — тот же герой.
	var again := _new_session(424242)
	_check(again.heroes.size() == 1 and JSON.stringify(again.heroes[0]) == JSON.stringify(hero), "runtime: same seed gives identical Magnus")
	# Сохранение schema v2 -> загрузка (roundtrip) с id magnus.
	var file_session = GameSession.new(FILE_SAVE_PATH)
	file_session.new_game_seed = 424242
	file_session.load_or_create()
	file_session.apply_battle_result(true, {})
	_check(file_session.save_progress(), "runtime: authored hero saved in v2 save")
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(FILE_SAVE_PATH))
	_check(typeof(saved) == TYPE_DICTIONARY and int((saved as Dictionary).get("schema_version", 0)) == 3, "runtime: save schema_version 3")
	var saved_hero: Dictionary = ((saved as Dictionary).get("heroes", []) as Array)[0]
	_check(String(saved_hero.get("id", "")) == "magnus", "runtime: saved hero id magnus")
	var reloaded = GameSession.new(FILE_SAVE_PATH)
	reloaded.load_or_create()
	_check(reloaded.heroes.size() == 1 and String(reloaded.heroes[0].get("id", "")) == "magnus", "runtime: reloaded authored hero")
	_check(reloaded.heroes.size() == 1 and int((reloaded.heroes[0] as Dictionary).get("xp", 0)) > 0 and reloaded.floor_number == 2, "runtime: progress/xp persisted")
	_check(reloaded.starter_seed == 424242 and reloaded.solo_start and reloaded.is_guild_locked(), "runtime: solo state persisted")
	if reloaded.heroes.size() == 1:
		var reloaded_hero: Dictionary = reloaded.heroes[0]
		_check(String(reloaded_hero.get("content_source", "")) == "authored", "runtime: authored marker survives save")
		_check(String(((reloaded_hero.get("life", {}) as Dictionary).get("personality", {}) as Dictionary).get("bio", "")).contains("гифф"), "runtime: authored life survives save")
		_check(String(((reloaded_hero.get("rpg", {}) as Dictionary)).get("class_id", "")) == "class_paladin", "runtime: rpg survives save")
		_check(int((reloaded_hero.get("appearance", {}) as Dictionary).get("height_cm", 0)) == 212, "runtime: appearance survives save")
		_check(String(reloaded_hero.get("class", "")) == "Паладин" and String(reloaded_hero.get("rarity", "")) == "SSR" and int(reloaded_hero.get("stars", 0)) == 5 and String(reloaded_hero.get("element", "")) == "light" and (reloaded_hero.get("roles", []) as Array) == ["tank", "support"], "runtime: paladin SSR 5-star metadata (stars/element/roles) survives save")
	_check(reloaded.get_authored_hero_view("magnus").get("available", false), "runtime: reloaded session resolves authored view")
	_remove_tree(FILE_SAVE_PATH)

func _test_legacy_saves_and_dev_tools() -> void:
	# Старое сохранение (v2, 5 авторских legacy-героев h001..h005) читается как раньше.
	_remove_tree(LEGACY_SAVE_PATH)
	var party: Array[Dictionary] = _loader.load_starting_party()
	var manager = SaveManagerScript.new(LEGACY_SAVE_PATH)
	_check(manager.save_game({"heroes": party, "reserve": [], "floor": 3, "gold": 150}), "legacy: five-hero save written")
	var legacy = GameSession.new(LEGACY_SAVE_PATH)
	legacy.load_or_create()
	# Этап N2: лимит отряда 4 — старый 5-геройный сейв сохраняет всех (4+1 резерв).
	_check(legacy.heroes.size() == 4 and legacy.reserve.size() == 1 and String(legacy.heroes[0].get("id", "")) == "h001", "legacy: old save loads five fixed heroes as 4 party + 1 reserve")
	_check(not legacy.solo_start and not legacy.is_guild_locked() and legacy.floor_number == 3, "legacy: old save not solo and unlocked")
	_check(legacy.get_authored_hero_view("h001").is_empty(), "legacy: h001 has no authored view")
	_check(legacy.get_authored_views(["h001", "g101"]).is_empty(), "legacy: legacy ids produce no authored views")
	_remove_tree(LEGACY_SAVE_PATH)
	# HeroGenerator остаётся инструментом разработчика/тестов и работает.
	var config_loader = HeroGeneratorConfigLoader.new()
	var config: Dictionary = config_loader.load_config()
	_check(not config.is_empty(), "dev tool: hero generator config loads")
	var generator = HeroGenerator.new()
	var generated: Dictionary = generator.generate(424242, _catalogs, config)
	_check(bool(generated.get("ok", false)), "dev tool: HeroGenerator still generates heroes")
	var generated_hero: Dictionary = generated.get("hero", {}) if typeof(generated.get("hero", null)) == TYPE_DICTIONARY else {}
	_check(String(generated_hero.get("id", "")).begins_with("hero_") and String(generated_hero.get("id", "")).length() == 13, "dev tool: generated id format preserved")
	_check(generated_hero.has("generation_seed") and generated_hero.has("rpg") and generated_hero.has("life"), "dev tool: generated hero record complete")
	# Новая игра не использует генератор даже при недоступных RPG-каталогах:
	# fallback — минимальная валидная запись без rpg, не сгенерированный герой.
	var fallback_session = GameSession.new("", MemorySaveRepository.new())
	fallback_session.new_game_seed = 777
	fallback_session._rpg_loader = FailingCatalogLoader.new()
	fallback_session.load_or_create()
	_check(fallback_session.heroes.size() == 1 and not fallback_session.heroes[0].has("rpg"), "runtime fallback: catalogs unavailable -> minimal hero without rpg")
	_check(not fallback_session.heroes[0].has("generation_seed"), "runtime fallback: not a procedurally generated hero")
	_check(String(fallback_session.heroes[0].get("id", "")) != String(generated_hero.get("id", "never")), "runtime fallback: does not reuse generated hero id")

class FailingCatalogLoader:
	var last_error := ""
	func load_all() -> Dictionary:
		last_error = "fake catalog failure"
		return {}

func _test_h2_save_meta_and_old_h1_magnus_save() -> void:
	# H1-сейв Магнуса (реальный H1-профиль: человек-магус, Орден Чароборцев, Мудрец, SR,
	# 118/26/6, rpg/life/appearance/title) читается без потерь: запись героя сохраняется
	# как в сейве (без разрушительной миграции), а витрина строится по текущему
	# authored-контенту H2 (гифф-паладин, SSR/5★).
	var save_path := TEST_DIR + "/h1_magnus_save.json"
	_remove_tree(save_path)
	var old_magnus := {
		"id": "magnus", "name": "Магнус", "title": "Хранитель обугленных страниц", "class": "Магус", "rarity": "SR",
		"level": 1, "hp": 118, "max_hp": 118, "attack": 26, "defense": 6, "alive": true, "xp": 0,
		"content_source": "authored",
		"appearance": {"hair": "пепельно-серые пряди", "eyes": "янтарные", "build": "сухощавое", "feature": "ожог у брови", "height_cm": 186},
		"life": {"personality": {"bio": "Бывший переписчик библиотеки у Подножия, потерявший архив в ночном пожаре."}},
		"rpg": {
			"race_id": "race_human", "class_id": "class_magus", "subclass_id": "subclass_magus_orden_charobortsev",
			"background_id": "background_sage",
			"ability_scores": {"STR": 13, "DEX": 14, "CON": 14, "INT": 16, "WIS": 13, "CHA": 9},
			"skills": ["skill_arcana", "skill_history", "skill_investigation", "skill_athletics"],
			"proficiencies": ["armor_light", "armor_medium", "shield", "weapons_simple", "weapons_martial"],
			"known_spells": ["spell_ray_of_frost", "spell_shocking_grasp", "spell_shield", "spell_magic_missile"],
			"abilities": ["ability_magus_arcane_strike", "ability_magus_runic_ward"],
			"equipment": {"weapon": "item_guard_blade", "armor": "item_leather_armor", "trinket": "item_scout_lantern"},
			"inventory": [{"item_id": "item_restoration_draught", "quantity": 2}],
		},
	}
	var manager = SaveManagerScript.new(save_path)
	_check(manager.save_game({"heroes": [old_magnus], "reserve": [], "floor": 2, "gold": 150}), "h1 save: full legacy H1 Magnus profile save written")
	var loaded = GameSession.new(save_path)
	loaded.load_or_create()
	_check(loaded.heroes.size() == 1 and String(loaded.heroes[0].get("id", "")) == "magnus", "h1 save: old Magnus record loads")
	if loaded.heroes.size() == 1:
		var loaded_old: Dictionary = loaded.heroes[0]
		_check(String(loaded_old.get("class", "")) == "Магус" and int(loaded_old.get("max_hp", 0)) == 118 and String(loaded_old.get("title", "")) == "Хранитель обугленных страниц" and String((loaded_old.get("rpg", {}) as Dictionary).get("class_id", "")) == "class_magus", "h1 save: saved class/stats/rpg preserved without destructive migration")
	var old_view: Dictionary = loaded.get_authored_hero_view("magnus")
	_check(bool(old_view.get("available", false)) and String(old_view.get("class", "")) == "Паладин" and String(old_view.get("rarity", "")) == "SSR" and int(old_view.get("stars", 0)) == 5, "h1 save: showcase view uses current H2 authored content (%s / %s)" % [String(old_view.get("class", "")), String(old_view.get("rarity", ""))])
	_remove_tree(save_path)
	# SaveManager валидирует новые опциональные поля сейва (H2): stars/element/roles.
	var valid_hero := {
		"id": "magnus", "name": "Магнус", "class": "Паладин", "rarity": "SSR",
		"level": 1, "hp": 165, "max_hp": 165, "attack": 21, "defense": 4, "alive": true, "xp": 0,
		"stars": 5, "element": "light", "roles": ["tank", "support"],
	}
	var meta_path := TEST_DIR + "/h2_meta_save.json"
	for bad_case in [
		{"label": "stars string", "patch": {"stars": "пять"}},
		{"label": "stars zero", "patch": {"stars": 0}},
		{"label": "stars seven", "patch": {"stars": 7}},
		{"label": "element number", "patch": {"element": 5}},
		{"label": "element empty", "patch": {"element": "  "}},
		{"label": "roles string", "patch": {"roles": "tank"}},
		{"label": "roles empty", "patch": {"roles": []}},
		{"label": "roles duplicate", "patch": {"roles": ["tank", "tank"]}},
		{"label": "roles non-string", "patch": {"roles": ["tank", 7]}},
		{"label": "roles too many", "patch": {"roles": ["tank", "support", "damage", "control"]}},
	]:
		_remove_tree(meta_path)
		var bad_hero: Dictionary = valid_hero.duplicate(true)
		for key in (bad_case["patch"] as Dictionary).keys():
			bad_hero[String(key)] = (bad_case["patch"] as Dictionary)[key]
		var bad_manager = SaveManagerScript.new(meta_path)
		_check(not bad_manager.save_game({"heroes": [bad_hero], "reserve": [], "floor": 1, "gold": 100}), "meta save: %s rejected" % String(bad_case["label"]))
	_remove_tree(meta_path)
	var trimmed_hero: Dictionary = valid_hero.duplicate(true)
	trimmed_hero["element"] = " light "
	trimmed_hero["roles"] = [" tank ", "support"]
	var ok_manager = SaveManagerScript.new(meta_path)
	_check(ok_manager.save_game({"heroes": [trimmed_hero], "reserve": [], "floor": 1, "gold": 100}), "meta save: valid stars/element/roles accepted")
	var meta_session = GameSession.new(meta_path)
	meta_session.load_or_create()
	if meta_session.heroes.size() == 1:
		_check(int(meta_session.heroes[0].get("stars", 0)) == 5 and String(meta_session.heroes[0].get("element", "")) == "light" and (meta_session.heroes[0].get("roles", []) as Array) == ["tank", "support"], "meta save: stars/element/roles normalized and persisted (%s)" % str([meta_session.heroes[0].get("element", ""), meta_session.heroes[0].get("roles", [])]))
	_remove_tree(meta_path)

func _test_authored_view_model() -> void:
	var session := _new_session(424242)
	_check(session.get_authored_starter_pool_ids() == ["magnus"] || (session.get_authored_starter_pool_ids().size() == 1 and String(session.get_authored_starter_pool_ids()[0]) == "magnus"), "view: starter pool ids readable")
	var view: Dictionary = session.get_authored_hero_view("magnus")
	_check(bool(view.get("available", false)) and String(view.get("hero_id", "")) == "magnus", "view: available for magnus")
	_check(String(view.get("name", "")) == "Магнус" and String(view.get("title", "")) == "Щит новой семьи", "view: name/title")
	_check(String(view.get("class", "")) == "Паладин" and String(view.get("rarity", "")) == "SSR", "view: class/rarity")
	_check(int(view.get("stars", 0)) == 5 and String(view.get("element", "")) == "light" and (view.get("roles", []) as Array) == ["tank", "support"], "view: stars/element/roles exposed")
	var identity: Dictionary = view.get("identity", {})
	for key in ["portrait", "card", "full_art", "icon"]:
		var path := String(identity.get(key, ""))
		_check(not path.is_empty() and FileAccess.file_exists(path), "view: identity %s path exists (%s)" % [key, path])
	var animations: Dictionary = view.get("animations", {})
	_check(animations.size() == 6, "view: six animations in manifest (%d)" % animations.size())
	var expected_counts := {"idle": 4, "walk": 6, "attack": 5, "skill": 6, "hurt": 2, "death": 5}
	var expected_loop := {"idle": true, "walk": true, "attack": false, "skill": false, "hurt": false, "death": false}
	var expected_fps := {"idle": 6, "walk": 10, "attack": 12, "skill": 10, "hurt": 10, "death": 8}
	for anim_name in expected_counts.keys():
		var entry: Dictionary = animations.get(anim_name, {}) if animations.has(anim_name) else {}
		_check(not entry.is_empty(), "view: animation %s present" % anim_name)
		if entry.is_empty():
			continue
		_check(int(entry.get("fps", 0)) == int(expected_fps[anim_name]), "view: %s fps %d" % [anim_name, int(expected_fps[anim_name])])
		_check(bool(entry.get("loop", false)) == bool(expected_loop[anim_name]), "view: %s loop=%s" % [anim_name, str(expected_loop[anim_name])])
		var frames: Array = entry.get("frames", [])
		_check(frames.size() == int(expected_counts[anim_name]), "view: %s frame count %d (got %d)" % [anim_name, int(expected_counts[anim_name]), frames.size()])
		for frame_path in frames:
			_check(FileAccess.file_exists(String(frame_path)), "view: %s frame file exists (%s)" % [anim_name, String(frame_path)])
	var frame_size: Dictionary = view.get("frame_size", {})
	_check(int(frame_size.get("width", 0)) == 48 and int(frame_size.get("height", 0)) == 48, "view: frame_size 48x48")
	var anchor: Dictionary = view.get("anchor", {})
	_check(int(anchor.get("x", 0)) == 24 and int(anchor.get("y", 0)) == 46, "view: anchor (24,46)")
	var attack_events: Array = (animations.get("attack", {}) as Dictionary).get("events", []) if animations.has("attack") else []
	_check(attack_events.size() == 1 and int((attack_events[0] as Dictionary).get("frame", -1)) == 2 and String((attack_events[0] as Dictionary).get("type", "")) == "hit", "view: attack hit event at frame 2")
	var dialogue_titles: Dictionary = view.get("dialogue_titles", {})
	_check(String(dialogue_titles.get("introduction", "")).contains("Знакомство"), "view: introduction title")
	_check(String(dialogue_titles.get("personal_story", "")).contains("Щит новой семьи"), "view: personal story title")
	var views: Dictionary = session.get_authored_views(["magnus", "h001", "g101"])
	_check(views.size() == 1 and views.has("magnus"), "view: authored views map filters non-authored ids")
	var identity_map: Dictionary = session.get_authored_identity_map(["magnus", "h001"])
	_check(identity_map.size() == 1 and (identity_map["magnus"] as Dictionary).has("portrait"), "view: identity map")
	_check(session.get_authored_hero_view("h001").is_empty(), "view: legacy hero has no authored view")
	_check(session.get_authored_hero_view("").is_empty(), "view: empty id has no authored view")
	# Реестр сессии: kind heroes валиден и стартовый пул валиден.
	_check(session.content_registry.load_manifest(), "session registry: manifest loads")
	var session_errors: Array = session.content_registry.validate_all()
	_check(session_errors.is_empty(), "session registry: validate_all clean (%s)" % _codes_summary(session_errors))
	var adapter = AuthoredHeroAdapter.new()
	_check(adapter.validate_starter_pool(session.content_registry).is_empty(), "session registry: starter pool clean")
