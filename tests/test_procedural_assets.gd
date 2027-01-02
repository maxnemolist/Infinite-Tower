extends SceneTree
## Оригинальные процедурные плейсхолдер-ассеты: генератор, манифест,
## fallback-загрузчик и подключение в UI (портреты героев/врагов, фон
## Башни, иконки) — без внешних изображений и сетевых зависимостей.

const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const ProceduralArt = preload("res://scripts/presentation/ui/procedural_art.gd")
const AssetLibrary = preload("res://scripts/presentation/ui/asset_library.gd")
const UiLayout = preload("res://scripts/presentation/ui/ui_layout.gd")
const UiTheme = preload("res://scripts/presentation/ui/ui_theme.gd")

const SAVE_DIR := "user://procedural_asset_tests"
const SAVE_PATH := "user://procedural_asset_tests/procedural_assets_save.json"

var _passed := 0
var _failed := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR))
	if dir_error != OK and DirAccess.open(SAVE_DIR) == null:
		printerr("FAIL: unable to create test directory %s (error %d)" % [SAVE_DIR, dir_error])
		quit(1)
		return
	_cleanup()
	_test_generator_contract()
	_test_determinism_and_variety()
	_test_manifest_and_files()
	_test_content_sync()
	_test_layer_boundaries()
	_test_asset_library()
	await _test_ui_hookup_wide()
	await _test_ui_hookup_compact()
	await _test_enemy_rows_and_battle()
	_cleanup()
	print("\nProceduralAssets tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _cleanup() -> void:
	var dir := DirAccess.open(SAVE_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_DIR + "/" + file_name))

# --- 1. Контракт генератора ------------------------------------------------

func _test_generator_contract() -> void:
	var specs: Array[Dictionary] = ProceduralArt.asset_specs()
	_check(specs.size() == 122, "specs: 24 heroes + 3 enemies + 1 background + 41 icons + 24 battle heroes + 3 battle enemies + 1 arena background + 1 hub background + 12 citizen portraits + 12 citizen sprites (got %d)" % specs.size())
	var paths: Dictionary = {}
	var kind_counts: Dictionary = {}
	for spec in specs:
		var path := String(spec.get("path", ""))
		var kind := String(spec.get("kind", ""))
		kind_counts[kind] = int(kind_counts.get(kind, 0)) + 1
		_check(not path.is_empty() and path.begins_with("res://assets/generated/"), "specs: path under generated assets (%s)" % path)
		_check(path.ends_with(".png"), "specs: png path (%s)" % path)
		_check(not paths.has(path), "specs: unique path (%s)" % path)
		paths[path] = true
		_check(not path.contains("..") and not path.contains("\\"), "specs: no traversal in path (%s)" % path)
		var image: Image = ProceduralArt.render_spec(spec)
		_check(image != null and not image.is_empty(), "specs: image rendered for %s" % path)
		if image == null:
			continue
		_check(image.get_width() == int(spec["width"]) and image.get_height() == int(spec["height"]), "specs: size %dx%d for %s" % [int(spec["width"]), int(spec["height"]), path])
		_check(image.get_format() == Image.FORMAT_RGBA8, "specs: RGBA8 format for %s" % path)
	_check(int(kind_counts.get("hero", 0)) == 24, "specs: 24 hero portraits (9 base + 15 homebrew)")
	_check(int(kind_counts.get("enemy", 0)) == 3, "specs: 3 enemy portraits")
	_check(int(kind_counts.get("background", 0)) == 1, "specs: 1 tower background")
	_check(int(kind_counts.get("icon", 0)) == 41, "specs: 41 icons (30 base + 11 stage 38)")
	_check(int(kind_counts.get("battle_hero", 0)) == 24, "specs: 24 battle hero sprites (9 base + 15 homebrew)")
	_check(int(kind_counts.get("battle_enemy", 0)) == 3, "specs: 3 battle enemy sprites")
	_check(int(kind_counts.get("arena_background", 0)) == 1, "specs: 1 arena background")
	_check(int(kind_counts.get("hub_background", 0)) == 1, "specs: 1 hub background")
	_check(int(kind_counts.get("citizen_portrait", 0)) == 12, "specs: 12 citizen portraits (6 professions x N/R)")
	_check(int(kind_counts.get("citizen_sprite", 0)) == 12, "specs: 12 citizen sprites (6 professions x N/R)")
	_check(ProceduralArt.CITIZEN_PORTRAIT_SIZE == 96, "specs: citizen portrait size 96")
	_check(ProceduralArt.CITIZEN_SPRITE_SIZE == Vector2i(64, 96), "specs: citizen sprite size 64x96")
	_check(ProceduralArt.HERO_PORTRAIT_SIZE == 96 and ProceduralArt.ENEMY_PORTRAIT_SIZE == 96, "specs: portrait size 96")
	_check(ProceduralArt.BATTLE_SPRITE_SIZE == Vector2i(96, 128), "specs: battle sprite size 96x128")
	_check(ProceduralArt.ARENA_BACKGROUND_SIZE == Vector2i(720, 240), "specs: arena background size 720x240")
	_check(ProceduralArt.HUB_BACKGROUND_SIZE == Vector2i(960, 360), "specs: hub background size 960x360")
	_check(ProceduralArt.TOWER_BACKGROUND_SIZE == Vector2i(1024, 72), "specs: background size 1024x72")
	_check(ProceduralArt.ICON_SIZE == 32, "specs: icon size 32")
	_check(ProceduralArt.ICON_NAMES.size() == 41 and _all_unique(ProceduralArt.ICON_NAMES), "specs: 41 unique icon names")
	_check(ProceduralArt.CITIZEN_PROFESSION_IDS.size() == 6 and ProceduralArt.CITIZEN_RARITIES == ["N", "R"], "specs: six citizen professions in N/R")
	_check(ProceduralArt.citizen_portrait_path("prof_cook", "N") == "res://assets/generated/portraits/citizens/prof_cook_n.png", "citizen portrait path: cook N")
	_check(ProceduralArt.citizen_portrait_path("prof_blacksmith", "R") == "res://assets/generated/portraits/citizens/prof_blacksmith_r.png", "citizen portrait path: blacksmith R")
	_check(ProceduralArt.citizen_sprite_path("prof_herbalist", "R") == "res://assets/generated/hub/citizens/prof_herbalist_r.png", "citizen sprite path: herbalist R")
	_check(ProceduralArt.citizen_portrait_path("prof_unknown", "N") == "", "citizen portrait path: unknown profession rejected")
	_check(ProceduralArt.citizen_portrait_path("prof_cook", "SSR") == "", "citizen portrait path: unsupported rarity rejected")
	_check(ProceduralArt.citizen_sprite_path("../bad", "N") == "", "citizen sprite path: unsafe slug rejected")
	_check(ProceduralArt.icon_asset_path("hub_kitchen") == "res://assets/generated/icons/hub_kitchen.png", "icon path: hub_kitchen")
	_check(ProceduralArt.icon_asset_path("prof_cook") == "res://assets/generated/icons/prof_cook.png", "icon path: prof_cook")
	_check(ProceduralArt.icon_asset_path("summon_civilian") == "res://assets/generated/icons/summon_civilian.png", "icon path: summon_civilian")
	# safe_slug защищает пути от обхода каталогов.
	_check(ProceduralArt.safe_slug("h001") == "h001", "slug: lowercase id kept")
	_check(ProceduralArt.safe_slug(" H001 ") == "h001", "slug: normalized case/trim")
	_check(ProceduralArt.safe_slug("hero_01") == "hero_01", "slug: underscore kept")
	for bad in ["", "  ", "..", "../x", "a/b", "a\\b", "h001!", "герой", "h001.png", "a b"]:
		_check(ProceduralArt.safe_slug(bad) == "", "slug: unsafe '%s' rejected" % bad)
	_check(ProceduralArt.hero_asset_path("../evil") == "", "slug: hero path empty for unsafe id")
	_check(ProceduralArt.icon_asset_path("no_such_icon") == "", "slug: unknown icon has no path")
	_check(ProceduralArt.enemy_asset_path("Неизвестный враг") == "", "slug: unknown enemy has no file path")
	# Известные ключи.
	_check(ProceduralArt.enemy_file_key("Пещерный зверь") == "enemy_cave_beast", "enemy key: cave beast")
	_check(ProceduralArt.enemy_file_key("Теневой охотник") == "enemy_shadow_hunter", "enemy key: shadow hunter")
	_check(ProceduralArt.enemy_file_key("Страж руин") == "enemy_ruin_guardian", "enemy key: ruin guardian")
	_check(ProceduralArt.hero_asset_path("h001") == "res://assets/generated/portraits/heroes/h001.png", "hero path: h001")
	_check(ProceduralArt.tower_background_path() == "res://assets/generated/backgrounds/tower_banner.png", "background path")
	_check(ProceduralArt.icon_asset_path("gold") == "res://assets/generated/icons/gold.png", "icon path: gold")
	_check(ProceduralArt.battle_hero_path("h001") == "res://assets/generated/arena/heroes/h001.png", "battle hero path: h001")
	_check(ProceduralArt.battle_hero_path("../evil") == "", "battle hero path: unsafe id rejected")
	_check(ProceduralArt.battle_enemy_path("Пещерный зверь") == "res://assets/generated/arena/enemies/enemy_cave_beast.png", "battle enemy path: cave beast")
	_check(ProceduralArt.battle_enemy_path("Неизвестный враг") == "", "battle enemy path: unknown rejected")
	_check(ProceduralArt.arena_background_path() == "res://assets/generated/arena/arena_background.png", "arena background path")
	_check(ProceduralArt.hub_background_path() == "res://assets/generated/hub/hub_background.png", "hub background path")
	_check(ProceduralArt.icon_asset_path("hub") == "res://assets/generated/icons/hub.png", "icon path: hub")
	_check(ProceduralArt.icon_asset_path("hub_tavern") == "res://assets/generated/icons/hub_tavern.png", "icon path: hub_tavern")

# --- 2. Детерминизм и различимость -----------------------------------------

func _test_determinism_and_variety() -> void:
	var a1: Image = ProceduralArt.hero_portrait("h001", "Воин", "R")
	var a2: Image = ProceduralArt.hero_portrait("h001", "Воин", "R")
	_check(a1.get_data() == a2.get_data(), "determinism: same hero args -> identical pixels")
	var a3: Image = ProceduralArt.hero_portrait("h001", "Воин", "SR")
	_check(a1.get_data() != a3.get_data(), "variety: rarity changes frame pixels")
	var a4: Image = ProceduralArt.hero_portrait("h002", "Лучник", "R")
	_check(a1.get_data() != a4.get_data(), "variety: different heroes differ")
	# Все контентные герои (24) попарно различны.
	var hero_hashes: Dictionary = {}
	for spec in ProceduralArt.HERO_SPECS:
		var params: Dictionary = spec
		var img: Image = ProceduralArt.hero_portrait(String(params["id"]), String(params["class"]), String(params["rarity"]))
		var key := _sha256_bytes(img.get_data())
		hero_hashes[key] = true
	_check(hero_hashes.size() == ProceduralArt.HERO_SPECS.size(), "variety: all 24 content hero portraits unique")
	# Классы дают разные силуэты даже при одинаковой редкости.
	var class_hashes: Dictionary = {}
	for kind in ["Воин", "Лучник", "Маг", "Поддержка", "Страж", "Алхимик", "Кровавый охотник", "Шаман", "Воевода", "Звездочёт", "Магус", "Мистик", "Егерь", "Хранитель рун", "Савант", "Альтернативный Варвар", "Альтернативный Воин", "Альтернативный монах", "Альтернативный Плут", "Неупокоенная душа", "Неизвестный"]:
		var img: Image = ProceduralArt.hero_portrait("probe", kind, "R")
		class_hashes[_sha256_bytes(img.get_data())] = true
	_check(class_hashes.size() == 21, "variety: twenty-one class silhouettes distinct (5 base + 15 homebrew + fallback)")
	# Fallback для неизвестного героя детерминирован и отличим от контентных.
	var unknown1: Image = ProceduralArt.hero_portrait("unknown_x", "Воин", "R")
	var unknown2: Image = ProceduralArt.hero_portrait("unknown_x", "Воин", "R")
	_check(unknown1.get_data() == unknown2.get_data(), "determinism: unknown hero fallback stable")
	_check(unknown1.get_data() != a1.get_data(), "variety: unknown hero differs from h001")
	# Враги.
	var beast: Image = ProceduralArt.enemy_portrait("Пещерный зверь")
	var shadow: Image = ProceduralArt.enemy_portrait("Теневой охотник")
	var guardian: Image = ProceduralArt.enemy_portrait("Страж руин")
	_check(beast.get_data() == ProceduralArt.enemy_portrait("Пещерный зверь").get_data(), "determinism: same enemy -> identical")
	_check(beast.get_data() != shadow.get_data() and shadow.get_data() != guardian.get_data() and beast.get_data() != guardian.get_data(), "variety: three enemy portraits distinct")
	var unknown_enemy: Image = ProceduralArt.enemy_portrait("Неизвестный враг")
	var unknown_enemy_other: Image = ProceduralArt.enemy_portrait("Другой враг")
	_check(unknown_enemy.get_data() == ProceduralArt.enemy_portrait("Неизвестный враг").get_data(), "determinism: unknown enemy fallback stable")
	_check(unknown_enemy.get_data() != unknown_enemy_other.get_data(), "variety: unknown enemy fallback depends on name")
	_check(unknown_enemy.get_data() != beast.get_data(), "variety: unknown enemy differs from known")
	# Фон Башни детерминирован и полностью непрозрачен (баннер перекрывает фон).
	var bg1: Image = ProceduralArt.tower_background()
	var bg2: Image = ProceduralArt.tower_background()
	_check(bg1.get_data() == bg2.get_data(), "determinism: tower background identical")
	_check(_opaque_pixels(bg1) == 1024 * 72, "content: tower background fully opaque")
	# Аспект фона согласован с баннером: при KEEP_ASPECT_COVERED видно ≥90%
	# высоты (луна, шпиль, холмы и передний план не обрезаются).
	_check(_visible_cover_fraction(Vector2(bg1.get_size()), Vector2(1232, 84)) >= 0.9, "content: wide banner shows >=90%% of background height (%.3f)" % _visible_cover_fraction(Vector2(bg1.get_size()), Vector2(1232, 84)))
	_check(_visible_cover_fraction(Vector2(bg1.get_size()), Vector2(772, 52)) >= 0.9, "content: compact banner shows >=90%% of background height (%.3f)" % _visible_cover_fraction(Vector2(bg1.get_size()), Vector2(772, 52)))
	# Ключевые элементы в видимой зоне: луна (яркие пиксели около 85.5%/24%) и
	# шпиль/башня (тёмный силуэт в центре).
	var moon_px := 0
	for y in range(8, 28):
		for x in range(855, 900):
			if bg1.get_pixel(x, y).v > 0.8:
				moon_px += 1
	_check(moon_px > 20, "content: moon present in visible band (%d bright px)" % moon_px)
	var tower_px := 0
	for y in range(8, 60):
		for x in range(496, 528):
			var c := bg1.get_pixel(x, y)
			if c.v < 0.25:
				tower_px += 1
	_check(tower_px > 400, "content: central tower silhouette present (%d dark px)" % tower_px)
	var top_band_colors := _region_distinct_colors(bg1, Rect2i(0, 0, 1024, 18))
	_check(top_band_colors >= 5, "content: top band has sky/stars/tower detail (%d colors)" % top_band_colors)
	_check(_distinct_colors(bg1) >= 24, "content: tower background has gradient/stars/towers (%d colors)" % _distinct_colors(bg1))
	# Иконки детерминированы, не пустые и различаются.
	var icon_hashes: Dictionary = {}
	for icon_name in ProceduralArt.ICON_NAMES:
		var img: Image = ProceduralArt.icon(icon_name)
		_check(img.get_size() == Vector2i(32, 32), "icons: %s is 32x32" % icon_name)
		_check(img.get_data() == ProceduralArt.icon(icon_name).get_data(), "icons: %s deterministic" % icon_name)
		_check(_opaque_pixels(img) > 20, "icons: %s has visible glyph (%d opaque px)" % [icon_name, _opaque_pixels(img)])
		_check(_opaque_pixels(img) < 32 * 32, "icons: %s has transparent background" % icon_name)
		icon_hashes[_sha256_bytes(img.get_data())] = true
	_check(icon_hashes.size() == ProceduralArt.ICON_NAMES.size(), "icons: all 41 glyphs unique")
	# Фон хаба-лобби: детерминирован, полностью непрозрачен, детализирован.
	var hub_bg1: Image = ProceduralArt.hub_background()
	var hub_bg2: Image = ProceduralArt.hub_background()
	_check(hub_bg1.get_data() == hub_bg2.get_data(), "determinism: hub background identical")
	_check(_opaque_pixels(hub_bg1) == 960 * 360, "content: hub background fully opaque")
	_check(_distinct_colors(hub_bg1) >= 24, "content: hub background has sky/ground/buildings detail (%d colors)" % _distinct_colors(hub_bg1))
	_check(ProceduralArt.hub_background_path() == "res://assets/generated/hub/hub_background.png", "hub background file path")
	var unknown_icon_a: Image = ProceduralArt.icon("no_such_icon")
	var unknown_icon_b: Image = ProceduralArt.icon("other_icon")
	_check(unknown_icon_a.get_data() == unknown_icon_b.get_data(), "icons: unknown icon deterministic placeholder")
	_check(_opaque_pixels(unknown_icon_a) > 20, "icons: unknown icon placeholder is not empty")
	# Насыщенность портретов.
	for spec in ProceduralArt.HERO_SPECS:
		var params: Dictionary = spec
		var img: Image = ProceduralArt.hero_portrait(String(params["id"]), String(params["class"]), String(params["rarity"]))
		_check(_distinct_colors(img) >= 16, "content: hero %s has at least 16 colors" % String(params["id"]))
		_check(_opaque_pixels(img) == 96 * 96, "content: hero %s portrait fully opaque" % String(params["id"]))

# --- 3. Манифест и файлы на диске ------------------------------------------

func _test_manifest_and_files() -> void:
	var manifest_path := ProceduralArt.manifest_path()
	_check(FileAccess.file_exists(manifest_path), "manifest: file exists")
	if not FileAccess.file_exists(manifest_path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	_check(typeof(parsed) == TYPE_DICTIONARY, "manifest: valid JSON object")
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var manifest: Dictionary = parsed
	_check(int(manifest.get("schema_version", 0)) == 1, "manifest: schema_version 1")
	_check(String(manifest.get("generator", "")) == "tools/build_placeholder_assets.gd", "manifest: generator recorded")
	_check(int(manifest.get("asset_count", -1)) == 122, "manifest: asset_count 122")
	var entries_by_path: Dictionary = {}
	if typeof(manifest.get("assets", null)) == TYPE_ARRAY:
		for entry in (manifest["assets"] as Array):
			if typeof(entry) == TYPE_DICTIONARY:
				entries_by_path[String((entry as Dictionary).get("path", ""))] = entry
	_check(entries_by_path.size() == 122, "manifest: 122 unique entries")
	for spec in ProceduralArt.asset_specs():
		var path := String(spec["path"])
		_check(FileAccess.file_exists(path), "files: exists %s" % path)
		_check(entries_by_path.has(path), "manifest: entry present %s" % path)
		if not FileAccess.file_exists(path) or not entries_by_path.has(path):
			continue
		var image: Image = ProceduralArt.render_spec(spec)
		var buffer := image.save_png_to_buffer()
		var file_bytes := FileAccess.get_file_as_bytes(path)
		_check(file_bytes == buffer, "files: PNG bytes equal regenerated buffer %s" % path)
		var entry: Dictionary = entries_by_path[path]
		_check(String(entry.get("sha256", "")) == _sha256_bytes(buffer), "manifest: sha256 matches %s" % path)
		_check(String(entry.get("pixel_sha256", "")) == _sha256_bytes(image.get_data()), "manifest: pixel_sha256 matches %s" % path)
		_check(int(entry.get("width", 0)) == int(spec["width"]) and int(entry.get("height", 0)) == int(spec["height"]), "manifest: dimensions match %s" % path)
		_check(String(entry.get("kind", "")) == String(spec["kind"]), "manifest: kind matches %s" % path)
		# Файл читается как изображение и совпадает по пикселям (без
		# предупреждений про экспорт — декодируем PNG из байтов).
		var decoded := Image.new()
		var decode_error := decoded.load_png_from_buffer(file_bytes)
		_check(decode_error == OK and decoded.get_data() == image.get_data(), "files: decodes to identical pixels %s" % path)

# --- 4. Синхронизация с контентом игры -------------------------------------

func _test_content_sync() -> void:
	var expected: Dictionary = {}
	for data_path in ["res://data/heroes.json", "res://data/gacha_heroes.json"]:
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(data_path))
		if typeof(parsed) != TYPE_DICTIONARY:
			continue
		var heroes: Variant = (parsed as Dictionary).get("heroes", [])
		if typeof(heroes) != TYPE_ARRAY:
			continue
		for hero_variant in (heroes as Array):
			if typeof(hero_variant) != TYPE_DICTIONARY:
				continue
			var hero: Dictionary = hero_variant
			expected[String(hero.get("id", ""))] = {
				"class": String(hero.get("class", "")),
				"rarity": String(hero.get("rarity", "")),
			}
	_check(expected.size() == 24, "sync: 24 content heroes in data (got %d)" % expected.size())
	_check(ProceduralArt.HERO_SPECS.size() == expected.size(), "sync: HERO_SPECS covers all content heroes")
	for spec in ProceduralArt.HERO_SPECS:
		var hero_id := String(spec["id"])
		_check(expected.has(hero_id), "sync: hero spec %s exists in data" % hero_id)
		if expected.has(hero_id):
			_check(String(spec["class"]) == String(expected[hero_id]["class"]), "sync: hero %s class matches data" % hero_id)
			_check(String(spec["rarity"]) == String(expected[hero_id]["rarity"]), "sync: hero %s rarity matches data" % hero_id)
			_check(ProceduralArt.RARITY_COLORS.has(String(spec["rarity"])), "sync: rarity color defined for %s" % String(spec["rarity"]))
	var rules_parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/battle_rules.json"))
	var enemy_names: Array = []
	if typeof(rules_parsed) == TYPE_DICTIONARY and typeof((rules_parsed as Dictionary).get("enemy_names", null)) == TYPE_ARRAY:
		enemy_names = (rules_parsed as Dictionary)["enemy_names"]
	_check(enemy_names.size() == 3, "sync: 3 enemy names in battle rules")
	_check(ProceduralArt.ENEMY_SPECS.size() == enemy_names.size(), "sync: ENEMY_SPECS matches battle rules count")
	for enemy_name in enemy_names:
		var matched := false
		for spec in ProceduralArt.ENEMY_SPECS:
			if String(spec["name"]) == String(enemy_name):
				matched = true
				break
		_check(matched, "sync: enemy spec present for '%s'" % String(enemy_name))
	_check(FileAccess.file_exists("res://tools/build_placeholder_assets.gd"), "sync: offline generator tool exists")

# --- 5. Границы слоёв -------------------------------------------------------

func _test_layer_boundaries() -> void:
	var art_source := FileAccess.get_file_as_string("res://scripts/presentation/ui/procedural_art.gd")
	_check(not art_source.is_empty(), "boundary: procedural_art.gd readable")
	for forbidden in [
		"FileAccess", "DirAccess", "GameSession", "save_manager", "battle_manager", "BattleManager", "SaveManager",
		"scripts/application/", "scripts/combat/", "scripts/infrastructure/", "scripts/core/",
		"res://tools/", "res://tests/", "HTTPRequest", "HTTPClient", "RandomNumberGenerator", "Time.", "randi", "randf"
	]:
		_check(not art_source.contains(forbidden), "boundary: procedural_art.gd is pure (%s)" % forbidden)
	_check(art_source.contains("static func hero_portrait") and art_source.contains("static func enemy_portrait") and art_source.contains("static func tower_background") and art_source.contains("static func icon"), "boundary: procedural_art.gd exposes generator API")
	_check(art_source.contains("static func battle_hero_sprite") and art_source.contains("static func battle_enemy_sprite") and art_source.contains("static func arena_background"), "boundary: procedural_art.gd exposes battle arena generator API")
	var library_source := FileAccess.get_file_as_string("res://scripts/presentation/ui/asset_library.gd")
	_check(not library_source.is_empty(), "boundary: asset_library.gd readable")
	_check(library_source.contains("battle_hero_texture") and library_source.contains("battle_enemy_texture") and library_source.contains("arena_background"), "boundary: asset_library.gd exposes battle arena textures")
	for forbidden in [
		"GameSession", "save_manager", "battle_manager", "BattleManager", "SaveManager",
		"scripts/application/", "scripts/combat/", "scripts/infrastructure/", "scripts/core/",
		"res://tools/", "res://tests/", "HTTPRequest", "HTTPClient"
	]:
		_check(not library_source.contains(forbidden), "boundary: asset_library.gd has no game logic (%s)" % forbidden)
	var view_source := FileAccess.get_file_as_string("res://scripts/presentation/ui/game_view.gd")
	_check(view_source.contains("AssetLibrary") and view_source.contains("tower_background") and view_source.contains("hero_texture") and view_source.contains("enemy_texture") and view_source.contains("icon_texture"), "boundary: GameView uses AssetLibrary for all asset kinds")
	_check(view_source.contains("BattleArena") and view_source.contains("sync_arena_roster") and view_source.contains("play_arena_event") and view_source.contains("show_arena_result"), "boundary: GameView wires BattleArena")
	for forbidden in ["FileAccess", "DirAccess", "Image.load_from_file", "ImageTexture.create_from_image"]:
		_check(not view_source.contains(forbidden), "boundary: GameView has no direct file/texture IO (%s)" % forbidden)
	var tool_source := FileAccess.get_file_as_string("res://tools/build_placeholder_assets.gd")
	_check(tool_source.contains("ProceduralArt") and tool_source.contains("--check") and tool_source.contains("sha256"), "boundary: build tool uses generator, supports --check and hashes")
	_check(tool_source.contains("_collect_png_files") and tool_source.contains("schema_version") and tool_source.contains("generator") and tool_source.contains("unexpected stale PNG"), "boundary: build tool --check validates manifest metadata and rejects stale PNGs")

# --- 6. AssetLibrary: загрузка, кеш, fallback --------------------------------

func _test_asset_library() -> void:
	var library = AssetLibrary.new()
	_check(library.cached_entry_count() == 0 and library.disk_load_count() == 0 and library.fallback_count() == 0, "library: starts empty")
	# Все контентные герои: PNG с диска (файлы существуют) и пиксели совпадают
	# с генератором (в том числе для h001 — эталон для проверки нормализации).
	for spec in ProceduralArt.HERO_SPECS:
		var params: Dictionary = spec
		var hero_id := String(params["id"])
		var texture: Texture2D = library.hero_texture(hero_id, String(params["class"]), String(params["rarity"]))
		_check(texture != null, "library: hero texture %s" % hero_id)
		if texture == null:
			continue
		_check(texture.get_size() == Vector2(96, 96), "library: hero %s size 96" % hero_id)
		var expected: Image = ProceduralArt.hero_portrait(hero_id, String(params["class"]), String(params["rarity"]))
		_check(_images_visually_equal(texture.get_image(), expected), "library: hero %s pixels match generator (disk PNG)" % hero_id)
	_check(library.disk_load_count() == 24 and library.fallback_count() == 0, "library: all 24 heroes loaded from disk without fallback")
	# Кеш: тот же экземпляр текстуры, счётчик загрузок не растёт.
	var before := library.cached_entry_count()
	var h001_a: Texture2D = library.hero_texture("h001", "Воин", "R")
	var h001_b: Texture2D = library.hero_texture("h001", "Воин", "R")
	_check(is_same(h001_a, h001_b), "library: hero texture cached (same instance)")
	_check(library.cached_entry_count() == before, "library: cache size stable on repeat")
	# Враги с диска.
	for spec in ProceduralArt.ENEMY_SPECS:
		var enemy_name := String(spec["name"])
		var texture: Texture2D = library.enemy_texture(enemy_name)
		_check(texture != null and texture.get_size() == Vector2(96, 96), "library: enemy '%s' 96x96" % enemy_name)
		if texture != null:
			var expected: Image = ProceduralArt.enemy_portrait(enemy_name)
			_check(_images_visually_equal(texture.get_image(), expected), "library: enemy '%s' pixels match generator" % enemy_name)
	_check(library.fallback_count() == 0, "library: enemies loaded from disk")
	var beast_a: Texture2D = library.enemy_texture("Пещерный зверь")
	_check(is_same(beast_a, library.enemy_texture("Пещерный зверь")), "library: enemy texture cached")
	# Фон Башни.
	var bg: Texture2D = library.tower_background()
	_check(bg != null and bg.get_size() == Vector2(1024, 72), "library: tower background 1024x72")
	if bg != null:
		_check(_images_visually_equal(bg.get_image(), ProceduralArt.tower_background()), "library: background pixels match generator")
	_check(is_same(bg, library.tower_background()), "library: background cached")
	# Все иконки.
	for icon_name in ProceduralArt.ICON_NAMES:
		var texture: Texture2D = library.icon_texture(icon_name)
		_check(texture != null and texture.get_size() == Vector2(32, 32), "library: icon %s 32x32" % icon_name)
		if texture != null:
			_check(_images_visually_equal(texture.get_image(), ProceduralArt.icon(icon_name)), "library: icon %s pixels match generator" % icon_name)
			_check(is_same(texture, library.icon_texture(icon_name)), "library: icon %s cached" % icon_name)
	_check(library.fallback_count() == 0, "library: all known assets loaded from disk")
	# Нормализация ключей: регистр/пробелы приводят к тому же файлу/кешу/глифу.
	var upper_hero: Texture2D = library.hero_texture(" H001 ", "Воин", "R")
	_check(is_same(upper_hero, h001_a), "library: hero id normalized to canonical slug (H001 == h001)")
	var upper_icon: Texture2D = library.icon_texture("GOLD")
	_check(is_same(upper_icon, library.icon_texture("gold")), "library: icon name normalized (GOLD == gold)")
	_check(upper_icon != null and _images_visually_equal(upper_icon.get_image(), ProceduralArt.icon("gold")), "library: normalized icon resolves to gold glyph")
	# Fallback неизвестного героя (файла нет).
	var fallback_hero: Texture2D = library.hero_texture("x_unknown", "Воин", "R")
	_check(fallback_hero != null and fallback_hero.get_size() == Vector2(96, 96), "library: unknown hero fallback 96x96")
	_check(library.fallback_count() == 1, "library: unknown hero uses fallback")
	if fallback_hero != null:
		var expected_unknown: Image = ProceduralArt.hero_portrait("x_unknown", "Воин", "R")
		_check(_images_visually_equal(fallback_hero.get_image(), expected_unknown), "library: unknown hero fallback pixels deterministic")
	# Верхний регистр неизвестного id — тот же канонический slug и тот же кеш.
	_check(is_same(fallback_hero, library.hero_texture("X_UNKNOWN", "Воин", "R")), "library: unknown hero id normalized (X_UNKNOWN == x_unknown)")
	# Два разных неизвестных героя различаются портретами.
	var fallback_hero_b: Texture2D = library.hero_texture("x_unknown_b", "Воин", "R")
	_check(fallback_hero_b != null and fallback_hero != null and not is_same(fallback_hero, fallback_hero_b), "library: distinct unknown heroes get distinct fallback portraits")
	if fallback_hero != null and fallback_hero_b != null:
		_check(not _images_visually_equal(fallback_hero.get_image(), fallback_hero_b.get_image()), "library: distinct unknown hero pixels differ")
	_check(is_same(fallback_hero, library.hero_texture("x_unknown", "Воин", "R")) and library.fallback_count() == 2, "library: unknown heroes cached separately")
	# Повреждённые/пустые данные не считаются текстурой (уходят в fallback).
	_check(library._decode_png(PackedByteArray()) == null, "library: empty bytes rejected")
	_check(library._decode_png(PackedByteArray([137, 80, 78, 71, 1, 2, 3, 4])) == null, "library: corrupted PNG header/body rejected")
	var corrupt_dir := ProjectSettings.globalize_path(SAVE_DIR)
	var corrupt_path := corrupt_dir + "/corrupt.png"
	var corrupt_file := FileAccess.open(corrupt_path, FileAccess.WRITE)
	if corrupt_file != null:
		corrupt_file.store_buffer(PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8]))
		corrupt_file.close()
	_check(library._load_texture_from_disk(corrupt_path) == null, "library: corrupted file on disk -> null (fallback path)")
	var empty_path := corrupt_dir + "/empty.png"
	var empty_file := FileAccess.open(empty_path, FileAccess.WRITE)
	if empty_file != null:
		empty_file.close()
	_check(library._load_texture_from_disk(empty_path) == null, "library: empty file on disk -> null (fallback path)")
	var valid_bytes_path := corrupt_dir + "/valid.png"
	var valid_file := FileAccess.open(valid_bytes_path, FileAccess.WRITE)
	if valid_file != null:
		valid_file.store_buffer(ProceduralArt.icon("gold").save_png_to_buffer())
		valid_file.close()
	var valid_texture: Texture2D = library._load_texture_from_disk(valid_bytes_path)
	_check(valid_texture != null and _images_visually_equal(valid_texture.get_image(), ProceduralArt.icon("gold")), "library: valid PNG file decodes without import")
	_check(library.fallback_count() == 2, "library: failed file loads do not increment fallback counter directly")
	# Небезопасный id не превращается в путь, но даёт валидный fallback.
	var unsafe: Texture2D = library.hero_texture("../evil", "Маг", "SR")
	_check(unsafe != null and unsafe.get_size() == Vector2(96, 96), "library: unsafe hero id falls back safely")
	_check(ProceduralArt.hero_asset_path("../evil") == "", "library: unsafe id never maps to path")
	var empty_hero: Texture2D = library.hero_texture("", "", "")
	_check(empty_hero != null and empty_hero.get_size() == Vector2(96, 96), "library: empty hero id falls back")
	# Fallback неизвестного врага и иконки.
	var unknown_enemy: Texture2D = library.enemy_texture("Неизвестный враг")
	_check(unknown_enemy != null and unknown_enemy.get_size() == Vector2(96, 96), "library: unknown enemy fallback 96x96")
	_check(is_same(unknown_enemy, library.enemy_texture("Неизвестный враг")), "library: unknown enemy fallback cached")
	var unknown_icon: Texture2D = library.icon_texture("no_such_icon")
	_check(unknown_icon != null and unknown_icon.get_size() == Vector2(32, 32), "library: unknown icon fallback 32x32")
	_check(library.fallback_count() == 6, "library: fallback count tracks generated assets (got %d)" % library.fallback_count())
	# Сброс кеша.
	library.clear_cache()
	_check(library.cached_entry_count() == 0 and library.disk_load_count() == 0 and library.fallback_count() == 0, "library: clear_cache resets state")
	var after_reset: Texture2D = library.icon_texture("gold")
	_check(after_reset != null and not is_same(after_reset, unknown_icon), "library: reload after clear_cache works")

# --- 7. Подключение в UI ---------------------------------------------------

## Легаси-сохранение (без solo_start): полный отряд из 5 контентных героев,
## чтобы UI-проверки портретов карточек проверяли h001–h005, как раньше.
func _write_legacy_save() -> bool:
	var heroes := HeroContentLoader.new().load_starting_party()
	var payload := {
		"version": 1,
		"schema_version": 2,
		"heroes": heroes,
		"floor": 1,
		"gold": 100
	}
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload))
	file.close()
	return true

func _spawn_game(viewport_size: Vector2i) -> Dictionary:
	_write_legacy_save()
	var root := SubViewport.new()
	root.size = viewport_size
	_scene_root_add(root)
	var scene: PackedScene = load("res://scenes/main.tscn")
	var game = scene.instantiate()
	game.save_manager.save_path = SAVE_PATH
	game.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	game.start_tutorial_on_new_game = false
	game.upgrade_legacy_save_on_start = false
	root.add_child(game)
	return {"viewport": root, "game": game}

var _root_node: Node

func _scene_root_add(node: Node) -> void:
	if _root_node == null:
		_root_node = Node.new()
		get_root().add_child(_root_node)
	_root_node.add_child(node)

func _collect_buttons(node: Node, result: Array) -> void:
	for child in node.get_children():
		if child is Button:
			result.append(child)
		_collect_buttons(child, result)

func _test_ui_hookup_wide() -> void:
	var spawned := _spawn_game(Vector2i(1280, 720))
	var viewport: SubViewport = spawned["viewport"]
	var game = spawned["game"]
	await process_frame
	await process_frame
	var view = game.view
	var label := "1280x720"
	# Фон Башни в баннере.
	_check(view.banner != null and view.banner_background != null, "%s: banner nodes exist" % label)
	_check(view.banner_background.texture != null, "%s: tower background texture assigned" % label)
	_check(view.banner_background.texture.get_size() == Vector2(1024, 72), "%s: tower background texture size" % label)
	_check(view.banner_background.texture.get_image().get_region(Rect2i(0, 0, 1024, 18)).get_size() == Vector2i(1024, 18), "%s: background top band available" % label)
	_check(is_same(view.banner_background.texture, view.assets.tower_background()), "%s: banner uses shared AssetLibrary background" % label)
	_check(view.banner.size.x == 1232.0 and int(view.banner.custom_minimum_size.y) == 84, "%s: banner fills width and uses wide height (size %s)" % [label, str(view.banner.size)])
	_check(view.banner_background.size == view.banner.size, "%s: banner background covers banner" % label)
	_check(view.banner_background.expand_mode == TextureRect.EXPAND_IGNORE_SIZE and view.banner_background.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_COVERED, "%s: banner background stretches to cover" % label)
	_check(view.banner_background.mouse_filter == Control.MOUSE_FILTER_IGNORE, "%s: banner ignores mouse" % label)
	_check(view.title_label.is_inside_tree() and view.title_label.text.contains("INFINITE TOWER"), "%s: title preserved over banner" % label)
	# Иконки ресурсов в шапке.
	for icon_node in [view.status_floor_icon, view.status_gold_icon, view.status_guild_icon]:
		_check(icon_node != null and icon_node.texture != null and icon_node.visible, "%s: status icon present" % label)
		if icon_node != null:
			_check(icon_node.texture.get_size() == Vector2(32, 32), "%s: status icon source 32x32" % label)
			_check(icon_node.custom_minimum_size == Vector2(20, 20), "%s: status icon rendered at 20px" % label)
			_check(icon_node.mouse_filter == Control.MOUSE_FILTER_IGNORE, "%s: status icon ignores mouse" % label)
	_check(view.status_label.text.contains("Этаж 1") and view.status_label.text.contains("Золото"), "%s: status text preserved" % label)
	_check(is_same(view.status_gold_icon.texture, view.assets.icon_texture("gold")), "%s: status gold icon from library" % label)
	# Карточки героев: портреты-иконки на кнопках.
	_check(game.hero_container.get_child_count() == 4, "%s: four hero cards (party limit 4)" % label)
	var card_hashes: Dictionary = {}
	for index in range(game.hero_container.get_child_count()):
		var card := game.hero_container.get_child(index) as Button
		_check(card != null, "%s: card %d is Button" % [label, index])
		if card == null:
			continue
		_check(card.icon != null and card.icon.get_size() == Vector2(96, 96), "%s: card %d has 96x96 portrait icon" % [label, index])
		_check(card.expand_icon == false, "%s: card %d icon does not expand" % [label, index])
		_check(int(card.get_theme_constant("icon_max_width")) == 40, "%s: card %d icon capped at 40" % [label, index])
		_check(card.text.contains("УР. 1") and card.text.contains("HP"), "%s: card %d text preserved" % [label, index])
		if card.icon != null:
			card_hashes[_sha256_bytes(card.icon.get_image().get_data())] = true
	_check(card_hashes.size() == 4, "%s: four distinct hero portraits on cards" % label)
	var first_card := game.hero_container.get_child(0) as Button
	var expected_h001: Image = ProceduralArt.hero_portrait("h001", "Воин", "R")
	_check(first_card != null and first_card.icon != null and _images_visually_equal(first_card.icon.get_image(), expected_h001), "%s: first card portrait matches h001 generator" % label)
	# Портрет в панели героя.
	_check(view.hero_detail_portrait != null and view.hero_detail_portrait.visible, "%s: hero detail portrait visible" % label)
	_check(view.hero_detail_portrait.texture != null and view.hero_detail_portrait.custom_minimum_size == Vector2(72, 72), "%s: hero detail portrait 72px with texture" % label)
	if view.hero_detail_portrait.texture != null:
		_check(_images_visually_equal(view.hero_detail_portrait.texture.get_image(), ProceduralArt.hero_portrait("h001", "Воин", "R")), "%s: hero detail portrait is selected hero h001" % label)
	_check(game.hero_detail_label.text.contains("RPG-профиль"), "%s: hero detail text preserved" % label)
	# Переключение героя обновляет портрет.
	(game.hero_container.get_child(1) as Button).pressed.emit()
	await process_frame
	if view.hero_detail_portrait.texture != null:
		_check(_images_visually_equal(view.hero_detail_portrait.texture.get_image(), ProceduralArt.hero_portrait("h002", "Лучник", "R")), "%s: hero detail portrait follows selection (h002)" % label)
	(game.hero_container.get_child(0) as Button).pressed.emit()
	await process_frame
	# Пустой герой скрывает портрет, следующий выбор — снова показывает.
	view.set_hero_detail("Нет героев.")
	_check(not view.hero_detail_portrait.visible and view.hero_detail_portrait.texture == null, "%s: empty hero id hides detail portrait" % label)
	_check(view.hero_detail_label.text == "Нет героев.", "%s: detail text still updated without hero" % label)
	(game.hero_container.get_child(0) as Button).pressed.emit()
	await process_frame
	_check(view.hero_detail_portrait.visible and view.hero_detail_portrait.texture != null, "%s: selecting hero restores detail portrait" % label)
	# 19 кнопок управления (включая «Взять в отряд»/«В резерв» и переключатель
	# категории призыва «Герои»/«Обыватели»): у всех иконки, размер колонки не изменился.
	var buttons: Array = []
	_collect_buttons(view.controls_scroll, buttons)
	_check(buttons.size() == 19, "%s: 19 control buttons" % label)
	var all_icons := true
	var all_capped := true
	for button in buttons:
		var b := button as Button
		if b.icon == null or b.icon.get_size() != Vector2(32, 32):
			all_icons = false
		if int(b.get_theme_constant("icon_max_width")) != 20:
			all_capped = false
		if b.custom_minimum_size.y < UiTheme.MIN_TOUCH_TARGET:
			all_capped = false
	_check(all_icons, "%s: all control buttons have icon textures" % label)
	_check(all_capped, "%s: all control buttons keep 20px icon cap and 48px touch height" % label)
	_check(is_same(view.start_button.icon, view.assets.icon_texture("start")), "%s: start button icon mapped" % label)
	_check(is_same(view.save_button.icon, view.assets.icon_texture("save")), "%s: save button icon mapped" % label)
	_check(is_same(view.summon_button.icon, view.assets.icon_texture("summon")), "%s: summon button icon mapped" % label)
	_check(is_same(view.claim_missions_button.icon, view.assets.icon_texture("missions")), "%s: missions button icon mapped" % label)
	_check(is_same(view.promote_button.icon, view.assets.icon_texture("promote")), "%s: promote button icon mapped" % label)
	_check(is_same(view.demote_button.icon, view.assets.icon_texture("demote")), "%s: demote button icon mapped" % label)
	var expected_controls_width := int(UiLayout.wide_column_widths(1280.0)["controls"])
	_check(absi(view.controls_panel.size.x - expected_controls_width) <= 1, "%s: controls column keeps width %d with icons (got %d)" % [label, expected_controls_width, view.controls_panel.size.x])
	_check(view.center_scroll.get_v_scroll_bar().max_value <= view.center_scroll.size.y + 1.0, "%s: battle panel still fits without scroll" % label)
	_check(view.log_box.size.y > 96.0, "%s: battle log still expands" % label)
	# Пустое состояние врагов: один Label-заглушка (как раньше).
	_check(game.enemy_container.get_child_count() == 1 and game.enemy_container.get_child(0) is Label, "%s: empty enemies placeholder preserved" % label)
	viewport.queue_free()
	await process_frame
	await process_frame

func _test_ui_hookup_compact() -> void:
	var spawned := _spawn_game(Vector2i(800, 450))
	var viewport: SubViewport = spawned["viewport"]
	var game = spawned["game"]
	await process_frame
	await process_frame
	var view = game.view
	var label := "800x450"
	_check(game.layout_mode() == "compact", "%s: compact mode" % label)
	_check(view.banner != null and int(view.banner.custom_minimum_size.y) == 52, "%s: compact banner height 52" % label)
	_check(view.banner_background.texture != null and view.banner_background.size.x == view.banner.size.x, "%s: banner background covers compact width" % label)
	_check(view.banner.size.y >= 52.0, "%s: compact banner has height (%0.1f)" % [label, view.banner.size.y])
	# Вкладки компактного режима с иконками.
	for tab in [["party", "party"], ["battle", "battle"], ["controls", "controls"]]:
		var tab_button: Button = view.compact_tab_button(String(tab[0]))
		_check(tab_button != null and tab_button.icon != null, "%s: tab %s has icon" % [label, String(tab[0])])
		if tab_button != null:
			_check(is_same(tab_button.icon, view.assets.icon_texture(String(tab[1]))), "%s: tab %s icon mapped" % [label, String(tab[0])])
			_check(int(tab_button.get_theme_constant("icon_max_width")) == 18, "%s: tab %s icon capped at 18" % [label, String(tab[0])])
			_check(tab_button.custom_minimum_size.y >= UiTheme.MIN_TOUCH_TARGET, "%s: tab %s keeps 48px touch height" % [label, String(tab[0])])
	# Активная панель «Бой» не выходит за нижний отступ, лог доступен.
	_check(view.center_panel.visible and view.center_panel.global_position.y + view.center_panel.size.y <= 450 - 10 + 1, "%s: battle panel inside bottom margin with banner" % label)
	_check(view.log_box.size.y >= 60.0, "%s: battle log usable height (%0.1f)" % [label, view.log_box.size.y])
	view.set_compact_tab("party")
	await process_frame
	_check(game.hero_container.get_child_count() == 4 and (game.hero_container.get_child(0) as Button).icon != null, "%s: party cards have portraits in compact" % label)
	_check(view.hero_detail_portrait.visible and view.hero_detail_portrait.texture != null, "%s: hero detail portrait visible in compact party tab" % label)
	# Все 19 кнопок в компактной панели управления с иконками и без роста ширины.
	var buttons: Array = []
	_collect_buttons(view.controls_scroll, buttons)
	_check(buttons.size() == 19, "%s: 19 control buttons" % label)
	var all_icons := true
	for button in buttons:
		if (button as Button).icon == null:
			all_icons = false
	_check(all_icons, "%s: all compact control buttons have icons" % label)
	_check(view.controls_panel.global_position.y + view.controls_panel.size.y <= 450 - 10 + 1, "%s: controls panel inside bottom margin" % label)
	viewport.queue_free()
	await process_frame
	await process_frame

func _test_enemy_rows_and_battle() -> void:
	var spawned := _spawn_game(Vector2i(1280, 720))
	var viewport: SubViewport = spawned["viewport"]
	var game = spawned["game"]
	await process_frame
	await process_frame
	var view = game.view
	var label := "enemies"
	# Явная отрисовка: портрет + подпись, поверженный приглушён.
	view.render_enemies([
		{"id": "e0", "name": "Пещерный зверь", "hp": 30, "max_hp": 66, "attack": 9},
		{"id": "e1", "name": "Теневой охотник", "hp": 0, "max_hp": 44, "attack": 9},
		{"id": "e2", "name": "Неизвестный враг", "hp": 12, "max_hp": 12, "attack": 1},
	])
	_check(game.enemy_container.get_child_count() == 3, "%s: three enemy rows rendered" % label)
	if game.enemy_container.get_child_count() == 3:
		var row0 := game.enemy_container.get_child(0) as HBoxContainer
		_check(row0 != null and row0.get_child_count() == 2, "%s: row is HBox with portrait+label" % label)
		if row0 != null:
			var portrait0 := row0.get_child(0) as TextureRect
			var text0 := row0.get_child(1) as Label
			_check(portrait0 != null and portrait0.texture != null, "%s: row 0 portrait texture" % label)
			if portrait0 != null and portrait0.texture != null:
				_check(_images_visually_equal(portrait0.texture.get_image(), ProceduralArt.enemy_portrait("Пещерный зверь")), "%s: row 0 portrait matches cave beast" % label)
				_check(portrait0.custom_minimum_size == Vector2(40, 40), "%s: row 0 portrait 40px" % label)
			_check(text0 != null and text0.text == "Пещерный зверь   HP 30/66   ATK 9", "%s: row 0 text preserved" % label)
			_check(row0.modulate.a == 1.0, "%s: living enemy row fully opaque" % label)
		var row1 := game.enemy_container.get_child(1) as HBoxContainer
		if row1 != null:
			var text1 := row1.get_child(1) as Label
			_check(text1 != null and text1.text == "Теневой охотник   HP 0/44   ATK 9", "%s: row 1 text preserved" % label)
			_check(is_equal_approx(row1.modulate.a, 0.5), "%s: defeated enemy row dimmed" % label)
		var row2 := game.enemy_container.get_child(2) as HBoxContainer
		if row2 != null:
			var portrait2 := row2.get_child(0) as TextureRect
			_check(portrait2 != null and portrait2.texture != null, "%s: unknown enemy portrait falls back" % label)
			if portrait2 != null and portrait2.texture != null:
				_check(_images_visually_equal(portrait2.texture.get_image(), ProceduralArt.enemy_portrait("Неизвестный враг")), "%s: unknown enemy portrait deterministic fallback" % label)
	# Пустой список снова даёт одну заглушку.
	view.render_enemies([])
	_check(game.enemy_container.get_child_count() == 1 and game.enemy_container.get_child(0) is Label, "%s: empty render restores placeholder" % label)
	# Реальный бой: старт кнопкой (через InputAdapter), враги получают портреты.
	game.start_button.pressed.emit()
	await process_frame
	await process_frame
	_check(game.battle_running and game.battle != null, "%s: battle started" % label)
	if game.battle != null:
		_check(game.enemy_container.get_child_count() == game.battle.enemies.size() and game.battle.enemies.size() >= 1, "%s: battle enemies rendered (%d)" % [label, game.enemy_container.get_child_count()])
		var all_portraits := true
		for child in game.enemy_container.get_children():
			if not (child is HBoxContainer) or child.get_child_count() != 2 or not (child.get_child(0) is TextureRect) or (child.get_child(0) as TextureRect).texture == null:
				all_portraits = false
		_check(all_portraits, "%s: every battle enemy row has portrait texture" % label)
	# Карточки героев в бою тоже с портретами.
	var cards_ok: bool = game.battle != null and game.hero_container.get_child_count() == game.battle.party.size()
	if cards_ok:
		for child in game.hero_container.get_children():
			if not (child is Button) or (child as Button).icon == null:
				cards_ok = false
	_check(cards_ok, "%s: battle hero cards keep portrait icons" % label)
	viewport.queue_free()
	await process_frame
	await process_frame

# --- Вспомогательные --------------------------------------------------------

func _all_unique(values: Array) -> bool:
	var seen: Dictionary = {}
	for value in values:
		if seen.has(value):
			return false
		seen[value] = true
	return true

## Доля высоты исходника, видимая при `STRETCH_KEEP_ASPECT_COVERED` в
## прямоугольнике `target` (0..1).
func _visible_cover_fraction(source_size: Vector2, target_size: Vector2) -> float:
	if source_size.x <= 0.0 or source_size.y <= 0.0 or target_size.x <= 0.0 or target_size.y <= 0.0:
		return 0.0
	var scale_factor := maxf(target_size.x / source_size.x, target_size.y / source_size.y)
	var visible_h := target_size.y / scale_factor
	return clampf(visible_h / source_size.y, 0.0, 1.0)

func _region_distinct_colors(image: Image, rect: Rect2i) -> int:
	var seen: Dictionary = {}
	for y in range(maxi(0, rect.position.y), mini(image.get_height(), rect.position.y + rect.size.y)):
		for x in range(maxi(0, rect.position.x), mini(image.get_width(), rect.position.x + rect.size.x)):
			seen[image.get_pixel(x, y).to_rgba32()] = true
	return seen.size()

func _distinct_colors(image: Image) -> int:
	var seen: Dictionary = {}
	var step := 1 if image.get_width() * image.get_height() <= 4096 else 3
	var w := image.get_width()
	var h := image.get_height()
	var y := 0
	while y < h:
		var x := 0
		while x < w:
			seen[image.get_pixel(x, y).to_rgba32()] = true
			x += step
		y += step
	return seen.size()

func _opaque_pixels(image: Image) -> int:
	var count := 0
	for y in range(image.get_height()):
		for x in range(image.get_width()):
			if image.get_pixel(x, y).a > 0.5:
				count += 1
	return count

## Визуальное равенство пикселей: у импортированных PNG Godot может менять
## RGB под полностью прозрачными пикселями (alpha = 0) — для отрисовки это
## неразличимо, поэтому сравниваем альфу и RGB только у видимых пикселей.
func _images_visually_equal(a: Image, b: Image) -> bool:
	if a == null or b == null or a.get_size() != b.get_size():
		return false
	for y in range(a.get_height()):
		for x in range(a.get_width()):
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			if ca.a == 0.0 and cb.a == 0.0:
				continue
			if ca != cb:
				return false
	return true

func _sha256_bytes(bytes: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()
