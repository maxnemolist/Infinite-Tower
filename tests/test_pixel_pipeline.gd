extends SceneTree
## Этап 2A: пиксельный технический каркас — настройки проекта (nearest, pixel
## snapping), внутреннее разрешение мира 640×360, целочисленное масштабирование
## с letterbox, целостность пиксельных ассетов окружения и эталонов Магнуса.

const PixelScale = preload("res://scripts/presentation/world/pixel_scale.gd")
const AssetLibrary = preload("res://scripts/presentation/ui/asset_library.gd")

const TILESET_PATH := "res://content/environments/env_camp_foothold/tileset.png"

var _passed := 0
var _failed := 0

func _init() -> void:
	_test_project_settings()
	_test_world_constants()
	_test_integer_scale_layout()
	_test_window_layout()
	_test_environment_assets()
	_test_palette_sync()
	_test_magnus_sprite_standard()
	print("\nPixel pipeline tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _test_project_settings() -> void:
	var filter_setting := int(ProjectSettings.get_setting("rendering/textures/canvas_textures/default_texture_filter", -1))
	_check(filter_setting == 0, "project: default_texture_filter is Nearest (0), got %d" % filter_setting)
	_check(bool(ProjectSettings.get_setting("rendering/2d/snap/snap_2d_transforms_to_pixel", false)), "project: snap_2d_transforms_to_pixel enabled")
	_check(bool(ProjectSettings.get_setting("rendering/2d/snap/snap_2d_vertices_to_pixel", false)), "project: snap_2d_vertices_to_pixel enabled")
	_check(int(ProjectSettings.get_setting("display/window/size/viewport_width", 0)) == 1280, "project: UI viewport width 1280")
	_check(int(ProjectSettings.get_setting("display/window/size/viewport_height", 0)) == 720, "project: UI viewport height 720")
	_check(String(ProjectSettings.get_setting("display/window/stretch/mode", "")) == "canvas_items", "project: stretch mode canvas_items")
	_check(String(ProjectSettings.get_setting("display/window/stretch/aspect", "")) == "expand", "project: stretch aspect expand")
	_check(String(ProjectSettings.get_setting("application/run/main_scene", "")) == "res://scenes/main.tscn", "project: main.tscn remains entry point")

func _test_world_constants() -> void:
	_check(PixelScale.WORLD_WIDTH == 640 and PixelScale.WORLD_HEIGHT == 360, "world: internal resolution 640x360")
	_check(PixelScale.WORLD_SIZE == Vector2(640, 360), "world: WORLD_SIZE vector")
	_check(PixelScale.TILE_SIZE == 16, "world: tile size 16 px")
	_check(PixelScale.WORLD_TILE_COLUMNS == 40 and PixelScale.WORLD_WIDTH == PixelScale.WORLD_TILE_COLUMNS * PixelScale.TILE_SIZE, "world: 40 tile columns per 640 px")
	_check(PixelScale.WORLD_HEIGHT == 360 and PixelScale.WORLD_HEIGHT >= 22 * PixelScale.TILE_SIZE, "world: height covers 22+ tile rows")
	_check(PixelScale.snap_to_world_pixel(Vector2(10.4, 20.6)) == Vector2(10, 21), "world: pixel snap rounds to whole pixels")

func _test_integer_scale_layout() -> void:
	var wide: Dictionary = PixelScale.compute_layout(Vector2(1280, 720))
	_check(int(wide["integer_scale"]) == 2 and is_equal_approx(float(wide["scale"]), 2.0), "scale 1280x720: integer scale 2")
	_check(wide["draw_size"] == Vector2(1280, 720) and wide["offset"] == Vector2.ZERO, "scale 1280x720: exact fill no letterbox")
	_check(bool(wide["integer_scaled"]), "scale 1280x720: integer scaled")
	var compact: Dictionary = PixelScale.compute_layout(Vector2(800, 450))
	_check(int(compact["integer_scale"]) == 1 and is_equal_approx(float(compact["scale"]), 1.0), "scale 800x450: integer scale 1")
	_check(compact["draw_size"] == Vector2(640, 360), "scale 800x450: world drawn 640x360 (no upscale blur)")
	_check(compact["offset"] == Vector2(80, 45), "scale 800x450: letterbox bars 80x45 (%s)" % str(compact["offset"]))
	var full_hd: Dictionary = PixelScale.compute_layout(Vector2(1920, 1080))
	_check(int(full_hd["integer_scale"]) == 3 and full_hd["draw_size"] == Vector2(1920, 1080) and full_hd["offset"] == Vector2.ZERO, "scale 1920x1080: integer scale 3")
	var qhd: Dictionary = PixelScale.compute_layout(Vector2(2560, 1440))
	_check(int(qhd["integer_scale"]) == 4 and qhd["draw_size"] == Vector2(2560, 1440), "scale 2560x1440: integer scale 4")
	var base: Dictionary = PixelScale.compute_layout(Vector2(640, 360))
	_check(int(base["integer_scale"]) == 1 and base["draw_size"] == Vector2(640, 360) and base["offset"] == Vector2.ZERO, "scale 640x360: native 1:1")
	var ultra_wide: Dictionary = PixelScale.compute_layout(Vector2(1000, 360))
	_check(int(ultra_wide["integer_scale"]) == 1 and ultra_wide["draw_size"] == Vector2(640, 360), "scale 1000x360: still integer scale 1")
	_check(ultra_wide["offset"] == Vector2(180, 0), "scale 1000x360: horizontal letterbox centered (%s)" % str(ultra_wide["offset"]))
	var small: Dictionary = PixelScale.compute_layout(Vector2(320, 180))
	_check(int(small["integer_scale"]) == 0 and is_equal_approx(float(small["scale"]), 0.5), "scale 320x180: fractional downscale fallback 0.5")
	_check(small["draw_size"] == Vector2(320, 180) and not bool(small["integer_scaled"]), "scale 320x180: downscaled draw size")
	for size in [Vector2(1280, 720), Vector2(800, 450), Vector2(1920, 1080), Vector2(1000, 360), Vector2(1024, 600)]:
		var layout: Dictionary = PixelScale.compute_layout(size)
		var draw_size: Vector2 = layout["draw_size"]
		var offset: Vector2 = layout["offset"]
		_check(draw_size.x <= size.x + 0.1 and draw_size.y <= size.y + 0.1, "scale %s: draw fits available area" % str(size))
		_check(offset.x >= 0.0 and offset.y >= 0.0 and offset.x + draw_size.x <= size.x + 0.1 and offset.y + draw_size.y <= size.y + 0.1, "scale %s: centered inside area" % str(size))
		_check(offset.x == floorf(offset.x) and offset.y == floorf(offset.y), "scale %s: integer offset" % str(size))

func _test_window_layout() -> void:
	# Реальное окно 800×450 при логическом canvas 1280×720 (stretch canvas_items):
	# физический мир 640×360 в (80,45), в логических единицах — (128,72,1024,576).
	var compact: Dictionary = PixelScale.compute_window_layout(Vector2(1280, 720), Vector2(800, 450))
	_check(is_equal_approx(float(compact["scale"]), 1.0) and int(compact["integer_scale"]) == 1, "window 800x450: physical integer scale 1")
	var physical_layout: Dictionary = compact["physical_layout"]
	_check(physical_layout["draw_size"] == Vector2(640, 360) and physical_layout["offset"] == Vector2(80, 45), "window 800x450: physical 640x360 at (80,45)")
	var logical_rect: Rect2 = compact["logical_rect"]
	_check(logical_rect == Rect2(128, 72, 1024, 576), "window 800x450: logical rect (128,72,1024,576) (%s)" % str(logical_rect))
	_check((compact["factor"] as Vector2).is_equal_approx(Vector2(0.625, 0.625)), "window 800x450: factor 0.625")
	_check(absf(logical_rect.size.x * (compact["factor"] as Vector2).x - 640.0) < 0.0001 and absf(logical_rect.size.y * (compact["factor"] as Vector2).y - 360.0) < 0.0001, "window 800x450: logical* factor == 640x360 exactly")
	var full_hd: Dictionary = PixelScale.compute_window_layout(Vector2(1280, 720), Vector2(1920, 1080))
	_check(is_equal_approx(float(full_hd["scale"]), 3.0) and full_hd["logical_rect"] == Rect2(0, 0, 1280, 720), "window 1920x1080: physical x3 -> logical fills 1280x720 (%s)" % str(full_hd["logical_rect"]))
	var native: Dictionary = PixelScale.compute_window_layout(Vector2(800, 450), Vector2(800, 450))
	_check(native["logical_rect"] == Rect2(80, 45, 640, 360), "window subviewport 800x450 (factor 1): logical (80,45,640,360)")
	# Неудачные размеры окна: физический размер восстанавливается из логического без дрейфа.
	for physical_size in [Vector2(1000, 562), Vector2(801, 451), Vector2(1440, 900), Vector2(2560, 1440)]:
		var layout: Dictionary = PixelScale.compute_window_layout(Vector2(1280, 720), physical_size)
		var rect: Rect2 = layout["logical_rect"]
		var factor: Vector2 = layout["factor"]
		var reconstructed := Vector2(rect.size.x * factor.x, rect.size.y * factor.y)
		var expected_draw: Vector2 = (layout["physical_layout"] as Dictionary)["draw_size"]
		_check(reconstructed.distance_to(expected_draw) < 0.0001, "window %s: reconstructed physical draw size matches (%s vs %s)" % [str(physical_size), str(reconstructed), str(expected_draw)])
		_check(rect.size.x > 0.0 and rect.size.y > 0.0, "window %s: positive logical rect" % str(physical_size))
		_check(int((layout["physical_layout"] as Dictionary)["integer_scale"]) >= 1, "window %s: integer scale >= 1" % str(physical_size))

func _test_environment_assets() -> void:
	_check(FileAccess.file_exists(TILESET_PATH), "assets: tileset PNG exists")
	var image := Image.new()
	var error := image.load_png_from_buffer(FileAccess.get_file_as_bytes(TILESET_PATH))
	_check(error == OK and image.get_width() == 128 and image.get_height() == 32, "assets: tileset decodes 128x32 (8x2 tiles 16px)")
	_check(image.get_width() % 16 == 0 and image.get_height() % 16 == 0, "assets: tileset dimensions are tile-aligned")
	# Тайлсет не пустой: есть непрозрачные пиксели и несколько цветов.
	var opaque := 0
	var colors := {}
	for y in range(image.get_height()):
		for x in range(image.get_width()):
			var c := image.get_pixel(x, y)
			if c.a > 0.5:
				opaque += 1
				colors[c.to_html(false)] = true
	_check(opaque == 128 * 32, "assets: all tileset pixels are opaque (%d)" % opaque)
	_check(colors.size() >= 12, "assets: tileset uses rich pixel palette (%d colours)" % colors.size())
	# JSON окружения и спрайты.
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://content/environments/env_camp_foothold.json"))
	_check(typeof(parsed) == TYPE_DICTIONARY, "assets: environment JSON parses")
	var env: Dictionary = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	var palette: Array = env.get("palette", [])
	_check(palette.size() >= 12, "assets: environment palette documented (%d colours)" % palette.size())
	for raw_color in palette:
		var text := String(raw_color)
		_check(text.begins_with("#") and text.length() == 7, "assets: palette colour %s is #rrggbb" % text)
	var tiles: Dictionary = (env.get("tileset", {}) as Dictionary).get("tiles", {})
	_check(tiles.size() == 16, "assets: 16 tile ids defined")
	var unique_cells := {}
	for raw_id in tiles.keys():
		var cell: Dictionary = tiles[raw_id]
		var col := int(cell.get("col", -1))
		var row := int(cell.get("row", -1))
		_check(col >= 0 and col < 8 and row >= 0 and row < 2, "assets: tile %s inside 8x2 atlas" % String(raw_id))
		unique_cells[Vector2i(col, row)] = true
	_check(unique_cells.size() == tiles.size(), "assets: tile atlas cells unique")
	var sprites: Dictionary = env.get("sprites", {})
	_check(sprites.size() == 19, "assets: 19 environment sprites declared (10 базовых + 9 хаба, этап 7a)")
	for raw_key in sprites.keys():
		var path := "res://content/" + String(sprites[raw_key])
		_check(FileAccess.file_exists(path), "assets: sprite %s exists" % String(raw_key))
		var sprite_image := Image.new()
		var sprite_error := sprite_image.load_png_from_buffer(FileAccess.get_file_as_bytes(path))
		_check(sprite_error == OK, "assets: sprite %s decodes" % String(raw_key))
		if sprite_error == OK:
			_check(sprite_image.get_width() >= 8 and sprite_image.get_height() >= 8 and sprite_image.get_width() <= 256 and sprite_image.get_height() <= 256, "assets: sprite %s size sane (%dx%d)" % [String(raw_key), sprite_image.get_width(), sprite_image.get_height()])
			_check(sprite_image.get_width() % 8 == 0 and sprite_image.get_height() % 8 == 0, "assets: sprite %s size multiple of 8" % String(raw_key))
			_check(sprite_image.detect_alpha() != Image.ALPHA_NONE, "assets: sprite %s has transparency" % String(raw_key))
	# AssetLibrary загружает тайлсет и спрайты по разрешённым путям (raw PNG из байтов).
	var library = AssetLibrary.new()
	var tileset_texture: Texture2D = library.texture_from_path(TILESET_PATH)
	_check(tileset_texture != null and tileset_texture.get_size() == Vector2(128, 32), "assets: AssetLibrary loads tileset texture")
	var gate_texture: Texture2D = library.texture_from_path("res://content/environments/env_camp_foothold/sprites/gate.png")
	_check(gate_texture != null and gate_texture.get_size() == Vector2(64, 64), "assets: AssetLibrary loads gate sprite 64x64")
	_check(library.texture_from_path("/abs/path.png") == null, "assets: AssetLibrary rejects non-res path")

func _test_palette_sync() -> void:
	# Палитры синхронизированы с генератором: цвета лагеря — до маркера
	# TOWER_ASSETS_BEGIN (env_camp_foothold), цвета Башни — внутри блока
	# TOWER_ASSETS_BEGIN..TOWER_ASSETS_END (env_tower_floor_001, этап 2B).
	var generator_source := FileAccess.get_file_as_string("res://tools/build_world_assets.gd")
	_check(not generator_source.is_empty(), "palette: generator source readable")
	var tower_start := generator_source.find("# TOWER_ASSETS_BEGIN")
	var tower_end := generator_source.find("# TOWER_ASSETS_END")
	_check(tower_start > 0 and tower_end > tower_start, "palette: generator tower markers present")
	var camp_source := generator_source.substr(0, tower_start) if tower_start > 0 else generator_source
	var tower_source := generator_source.substr(tower_start, tower_end - tower_start) if tower_start > 0 and tower_end > tower_start else ""
	var camp_result := _palette_matches(camp_source, "res://content/environments/env_camp_foothold.json")
	_check(bool(camp_result.get("ok", false)), "palette camp: all generator colours present in env_camp_foothold (missing %s, palette %d)" % [str(camp_result.get("missing", [])), int(camp_result.get("palette_size", 0))])
	var tower_result := _palette_matches(tower_source, "res://content/environments/env_tower_floor_001.json")
	_check(bool(tower_result.get("ok", false)), "palette tower: all generator colours present in env_tower_floor_001 (missing %s, palette %d)" % [str(tower_result.get("missing", [])), int(tower_result.get("palette_size", 0))])

func _palette_matches(generator_source: String, env_path: String) -> Dictionary:
	var regex := RegEx.new()
	regex.compile("Color\\(\\s*\"([0-9a-fA-F]{6})\"")
	var generator_colors := {}
	for result in regex.search_all(generator_source):
		generator_colors[("#" + result.get_string(1).to_lower())] = true
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(env_path))
	var env: Dictionary = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	var palette := {}
	for raw_color in (env.get("palette", []) as Array):
		palette[String(raw_color).to_lower()] = true
	var missing: Array = []
	var checked_colors := 0
	for color_key in generator_colors.keys():
		if color_key == "#ff00ff":
			continue  # отладочный fallback неизвестного тайла в генераторе, не часть палитры
		checked_colors += 1
		if not palette.has(color_key):
			missing.append(color_key)
	var ok := missing.is_empty() and palette.size() >= checked_colors and checked_colors >= 30
	return {"ok": ok, "missing": missing, "palette_size": palette.size(), "checked": checked_colors}

func _test_magnus_sprite_standard() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://content/heroes/magnus/animations/animations.json"))
	_check(typeof(parsed) == TYPE_DICTIONARY, "magnus: animations.json parses")
	var manifest: Dictionary = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	var frame_size: Dictionary = manifest.get("frame_size", {})
	_check(int(frame_size.get("width", 0)) == 48 and int(frame_size.get("height", 0)) == 48, "magnus: 48x48 frames")
	var anchor: Dictionary = manifest.get("anchor", {})
	_check(int(anchor.get("x", 0)) == 24 and int(anchor.get("y", 0)) == 46, "magnus: anchor (24,46)")
	var animations: Dictionary = manifest.get("animations", {})
	_check(animations.has("idle") and animations.has("walk"), "magnus: idle/walk animations exist")
	var idle_frames: Array = (animations.get("idle", {}) as Dictionary).get("frames", [])
	var walk_frames: Array = (animations.get("walk", {}) as Dictionary).get("frames", [])
	_check(idle_frames.size() == 4 and walk_frames.size() == 6, "magnus: idle 4 / walk 6 frames")
	for frame_path in [idle_frames[0], walk_frames[0]]:
		var full := "res://content/heroes/magnus/" + String(frame_path)
		_check(FileAccess.file_exists(full), "magnus: frame exists %s" % String(frame_path))
		var image := Image.new()
		_check(image.load_png_from_buffer(FileAccess.get_file_as_bytes(full)) == OK and image.get_size() == Vector2i(48, 48), "magnus: frame is 48x48 PNG (%s)" % String(frame_path))
