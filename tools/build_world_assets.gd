extends SceneTree
## Детерминированный генератор оригинальных пиксельных ресурсов мира (этап 2A):
## тайлсет 16 px и спрайты окружения лагеря «Приют Подножия» (docs/WORLD_EXPLORATION.md).
## Только процедурная графика проекта — сторонние ассеты не используются.
##
## Запись (по умолчанию):
##   Godot_v4.8-stable_win64.exe --headless --path . --script res://tools/build_world_assets.gd
## Проверка без записи (exit 0 — все файлы совпадают с бейкером, exit 1 — есть отличия/пропуски):
##   Godot_v4.8-stable_win64.exe --headless --path . --script res://tools/build_world_assets.gd -- --check
##
## Выходы (content/environments/env_camp_foothold/):
##   tileset.png — 8×2 тайлов 16×16 (128×32): grass, grass_flower, path, dirt,
##                 stone, stone_dark, water, water_deep, dark_grass, sand,
##                 wood, brick, moss_stone, leaves, path_dark, flowers
##   sprites/{tree,rock,fence,campfire,tent,gate,notice_board,signpost,chest,npc_gatekeeper}.png

const ENV_DIR := "res://content/environments/env_camp_foothold"
const TILE_SIZE := 16
const ATLAS_COLUMNS := 8
const ATLAS_ROWS := 2
const GENERATOR_ID := "tools/build_world_assets.gd"

const TILE_IDS := [
	"grass", "grass_flower", "path", "dirt", "stone", "stone_dark", "water", "water_deep",
	"dark_grass", "sand", "wood", "brick", "moss_stone", "leaves", "path_dark", "flowers",
]

# Палитра окружения (синхронизирована с content/environments/env_camp_foothold.json).
const C_OUTLINE := Color("17211c")
const C_GRASS := Color("3f7d3f")
const C_GRASS_DARK := Color("2f5e3a")
const C_GRASS_LIGHT := Color("63a455")
const C_FLOWER_Y := Color("f2d24a")
const C_FLOWER_W := Color("f4f1e2")
const C_PATH := Color("a57d4e")
const C_PATH_DARK := Color("8a6338")
const C_PATH_LIGHT := Color("c39a66")
const C_DIRT := Color("7a5a3a")
const C_DIRT_DARK := Color("5e432b")
const C_STONE := Color("8e96a0")
const C_STONE_DARK := Color("4c525e")
const C_STONE_SHADE := Color("6a727e")
const C_WATER := Color("2f6fb0")
const C_WATER_DEEP := Color("1f4a86")
const C_WATER_LIGHT := Color("8fc7ea")
const C_SAND := Color("d6c288")
const C_WOOD := Color("8a5c34")
const C_WOOD_DARK := Color("5a3c26")
const C_WOOD_LIGHT := Color("b07a46")
const C_BRICK := Color("7b4a3a")
const C_MOSS := Color("4f8a4a")
const C_LEAF := Color("2b6a3a")
const C_LEAF_LIGHT := Color("4f9a52")
const C_LEAF_DARK := Color("1c3f26")
const C_CANVAS := Color("e8dcc0")
const C_CANVAS_SHADE := Color("b9ab8a")
const C_TENT_RED := Color("b8483a")
const C_FLAME_OUT := Color("e8651f")
const C_FLAME_MID := Color("f7a02c")
const C_FLAME_CORE := Color("ffe27a")
const C_GATE_STONE := Color("3a3f52")
const C_GATE_DARK := Color("232736")
const C_GATE_VOID := Color("11141f")
const C_RUNE := Color("6fe3e8")
const C_GOLD := Color("f0bf4a")
const C_CLOAK := Color("3a5a8a")
const C_CLOAK_DARK := Color("263c61")
const C_SKIN := Color("d8a878")
const C_PAPER := Color("f2ecd8")

func _init() -> void:
	var check_only := false
	for arg in OS.get_cmdline_user_args():
		if String(arg) == "--check":
			check_only = true
	var outputs := _build_outputs()
	if outputs.is_empty():
		printerr("World assets build failed: no outputs generated")
		quit(1)
		return
	if check_only:
		quit(_run_check(outputs))
		return
	var write_code := _write_outputs(outputs)
	if write_code != 0:
		quit(write_code)
		return
	var check_code := _run_check(outputs)
	if check_code == 0:
		print("World assets saved: %d files (%s)" % [outputs.size(), GENERATOR_ID])
	quit(check_code)

func _build_outputs() -> Dictionary:
	var outputs := {}
	outputs[ENV_DIR + "/tileset.png"] = _tileset_image().save_png_to_buffer()
	var sprite_builders := {
		"tree": _sprite_tree,
		"rock": _sprite_rock,
		"fence": _sprite_fence,
		"campfire": _sprite_campfire,
		"tent": _sprite_tent,
		"gate": _sprite_gate,
		"notice_board": _sprite_notice_board,
		"signpost": _sprite_signpost,
		"chest": _sprite_chest,
		"npc_gatekeeper": _sprite_gatekeeper,
	}
	for key in sprite_builders.keys():
		var builder: Callable = sprite_builders[key]
		var image: Image = builder.call()
		outputs["%s/sprites/%s.png" % [ENV_DIR, String(key)]] = image.save_png_to_buffer()
	return outputs

func _write_outputs(outputs: Dictionary) -> int:
	for path in outputs.keys():
		var full := String(path)
		var dir_path := full.get_base_dir()
		var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))
		if dir_error != OK and DirAccess.open(dir_path) == null:
			printerr("World assets: unable to create directory %s (error %d)" % [dir_path, dir_error])
			return 1
		var file := FileAccess.open(full, FileAccess.WRITE)
		if file == null:
			printerr("World assets: unable to write %s (error %d)" % [full, FileAccess.get_open_error()])
			return 1
		file.store_buffer(outputs[path] as PackedByteArray)
		file.close()
	return 0

func _run_check(outputs: Dictionary) -> int:
	var missing: Array[String] = []
	var mismatched: Array[String] = []
	for path in outputs.keys():
		var full := String(path)
		if not FileAccess.file_exists(full):
			missing.append(full)
			continue
		var expected: PackedByteArray = outputs[path] as PackedByteArray
		var actual := FileAccess.get_file_as_bytes(full)
		if actual != expected:
			mismatched.append(full)
	for entry in missing:
		printerr("World assets check: missing %s" % entry)
	for entry in mismatched:
		printerr("World assets check: outdated %s" % entry)
	if not missing.is_empty() or not mismatched.is_empty():
		printerr("World assets check FAILED: %d missing, %d outdated (run tools/build_world_assets.gd)" % [missing.size(), mismatched.size()])
		return 1
	print("World assets check passed: %d files (%s)" % [outputs.size(), GENERATOR_ID])
	return 0

# --- Примитивы -----------------------------------------------------------------

func _new_image(width: int, height: int) -> Image:
	var image := Image.create(width, height, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	return image

func _px(img: Image, x: int, y: int, color: Color) -> void:
	if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
		return
	img.set_pixel(x, y, color)

func _rect(img: Image, x: int, y: int, w: int, h: int, color: Color) -> void:
	for yy in range(y, y + h):
		for xx in range(x, x + w):
			_px(img, xx, yy, color)

func _line(img: Image, x0: int, y0: int, x1: int, y1: int, color: Color, thick: int = 1) -> void:
	var dx := absi(x1 - x0)
	var dy := -absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var err := dx + dy
	var cx := x0
	var cy := y0
	var guard := 0
	while guard < 4096:
		guard += 1
		for oy in range(thick):
			for ox in range(thick):
				_px(img, cx + ox, cy + oy, color)
		if cx == x1 and cy == y1:
			break
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			cx += sx
		if e2 <= dx:
			err += dx
			cy += sy

func _disc(img: Image, cx: int, cy: int, r: int, color: Color) -> void:
	for yy in range(cy - r, cy + r + 1):
		for xx in range(cx - r, cx + r + 1):
			var dx := xx - cx
			var dy := yy - cy
			if dx * dx + dy * dy <= r * r:
				_px(img, xx, yy, color)

func _hash(x: int, y: int, salt: int) -> int:
	var value := (x * 73856093) ^ (y * 19349663) ^ (salt * 83492791)
	value = (value ^ (value >> 13)) * 1274126177
	return absi(value ^ (value >> 16))

# --- Тайлсет ---------------------------------------------------------------------

func _tileset_image() -> Image:
	var image := _new_image(ATLAS_COLUMNS * TILE_SIZE, ATLAS_ROWS * TILE_SIZE)
	for index in range(TILE_IDS.size()):
		var col := index % ATLAS_COLUMNS
		var row := index / ATLAS_COLUMNS
		_draw_tile(image, col * TILE_SIZE, row * TILE_SIZE, String(TILE_IDS[index]))
	return image

func _speckle(img: Image, ox: int, oy: int, base: Color, accents: Array, salt: int, density: int = 5) -> void:
	_rect(img, ox, oy, TILE_SIZE, TILE_SIZE, base)
	for yy in range(TILE_SIZE):
		for xx in range(TILE_SIZE):
			if _hash(xx, yy, salt) % density == 0:
				var accent: Color = accents[_hash(xx, yy, salt + 7) % accents.size()]
				_px(img, ox + xx, oy + yy, accent)

func _draw_tile(img: Image, ox: int, oy: int, tile_id: String) -> void:
	match tile_id:
		"grass":
			_speckle(img, ox, oy, C_GRASS, [C_GRASS_DARK, C_GRASS_LIGHT], 1, 4)
		"grass_flower":
			_speckle(img, ox, oy, C_GRASS, [C_GRASS_DARK, C_GRASS_LIGHT], 2, 5)
			_px(img, ox + 4, oy + 5, C_FLOWER_W)
			_px(img, ox + 4, oy + 6, C_FLOWER_Y)
			_px(img, ox + 11, oy + 10, C_FLOWER_Y)
			_px(img, ox + 12, oy + 11, C_FLOWER_W)
		"flowers":
			_speckle(img, ox, oy, C_GRASS, [C_GRASS_DARK, C_GRASS_LIGHT], 9, 6)
			for i in range(3):
				var fx := 3 + i * 4
				var fy := 4 + (i * 5) % 9
				_px(img, ox + fx, oy + fy, C_FLOWER_Y if i % 2 == 0 else C_FLOWER_W)
				_px(img, ox + fx + 1, oy + fy, C_FLOWER_Y)
		"dark_grass":
			_speckle(img, ox, oy, C_GRASS_DARK, [Color("24492e"), Color("3c7446")], 3, 5)
		"path":
			_speckle(img, ox, oy, C_PATH, [C_PATH_DARK, C_PATH_LIGHT], 4, 5)
		"path_dark":
			_speckle(img, ox, oy, C_PATH_DARK, [Color("6e4d2a"), C_PATH], 14, 5)
		"dirt":
			_speckle(img, ox, oy, C_DIRT, [C_DIRT_DARK, Color("93704a")], 5, 5)
		"stone":
			_rect(img, ox, oy, TILE_SIZE, TILE_SIZE, C_STONE)
			for yy in range(TILE_SIZE):
				for xx in range(TILE_SIZE):
					if yy % 8 == 0 or (xx + (yy / 8) * 4) % 8 == 0:
						_px(img, ox + xx, oy + yy, C_STONE_SHADE)
					elif _hash(xx, yy, 6) % 7 == 0:
						_px(img, ox + xx, oy + yy, Color("a4acb6"))
		"stone_dark":
			_rect(img, ox, oy, TILE_SIZE, TILE_SIZE, C_STONE_DARK)
			for yy in range(TILE_SIZE):
				for xx in range(TILE_SIZE):
					if yy % 8 == 7 or (xx + (yy / 8) * 8) % 8 == 7:
						_px(img, ox + xx, oy + yy, C_GATE_DARK)
					elif _hash(xx, yy, 8) % 9 == 0:
						_px(img, ox + xx, oy + yy, C_STONE_SHADE)
		"moss_stone":
			_rect(img, ox, oy, TILE_SIZE, TILE_SIZE, C_STONE)
			for yy in range(TILE_SIZE):
				for xx in range(TILE_SIZE):
					if yy % 8 == 0 or (xx + (yy / 8) * 4) % 8 == 0:
						_px(img, ox + xx, oy + yy, C_STONE_SHADE)
					elif _hash(xx, yy, 12) % 5 == 0 and yy < 10:
						_px(img, ox + xx, oy + yy, C_MOSS)
		"water":
			_speckle(img, ox, oy, C_WATER, [Color("2a62a0"), Color("3a7ec4")], 10, 4)
			for xx in range(2, TILE_SIZE - 4, 2):
				_px(img, ox + xx, oy + 5, C_WATER_LIGHT)
				_px(img, ox + xx + 1, oy + 11, C_WATER_LIGHT)
		"water_deep":
			_speckle(img, ox, oy, C_WATER_DEEP, [Color("183c70"), C_WATER], 11, 4)
			for xx in range(3, TILE_SIZE - 3, 3):
				_px(img, ox + xx, oy + 8, C_WATER)
		"sand":
			_speckle(img, ox, oy, C_SAND, [Color("c2ad72"), Color("e8d7a2")], 7, 5)
		"wood":
			_rect(img, ox, oy, TILE_SIZE, TILE_SIZE, C_WOOD)
			for yy in range(0, TILE_SIZE, 4):
				_line(img, ox, oy + yy, ox + TILE_SIZE - 1, oy + yy, C_WOOD_DARK)
			for xx in range(3, TILE_SIZE, 6):
				_px(img, ox + xx, oy + 2, C_WOOD_LIGHT)
		"brick":
			_rect(img, ox, oy, TILE_SIZE, TILE_SIZE, C_BRICK)
			for yy in range(0, TILE_SIZE, 4):
				_line(img, ox, oy + yy, ox + TILE_SIZE - 1, oy + yy, C_WOOD_DARK)
				var shift := 0 if (yy / 4) % 2 == 0 else 4
				for xx in range(shift, TILE_SIZE, 8):
					_line(img, ox + xx, oy + yy, ox + xx, oy + yy + 3, C_WOOD_DARK)
		"leaves":
			_speckle(img, ox, oy, C_LEAF, [C_LEAF_LIGHT, C_LEAF_DARK], 13, 3)
		_:
			_rect(img, ox, oy, TILE_SIZE, TILE_SIZE, Color("ff00ff"))

# --- Спрайты окружения -------------------------------------------------------------

func _outlined_blob(img: Image, cx: int, cy: int, r: int, fill: Color, outline: Color, highlight: Color) -> void:
	_disc(img, cx, cy, r + 1, outline)
	_disc(img, cx, cy, r, fill)
	_disc(img, cx - r / 3, cy - r / 3, maxi(1, r / 3), highlight)

func _sprite_tree() -> Image:
	var img := _new_image(32, 48)
	_rect(img, 12, 30, 8, 18, C_OUTLINE)
	_rect(img, 13, 30, 6, 17, C_WOOD_DARK)
	_rect(img, 14, 31, 2, 15, C_WOOD)
	_outlined_blob(img, 16, 16, 13, C_LEAF, C_LEAF_DARK, C_LEAF_LIGHT)
	_outlined_blob(img, 8, 22, 7, C_LEAF, C_LEAF_DARK, C_LEAF_LIGHT)
	_outlined_blob(img, 24, 22, 7, C_LEAF, C_LEAF_DARK, C_LEAF_LIGHT)
	_outlined_blob(img, 16, 10, 9, C_LEAF, C_LEAF_DARK, C_LEAF_LIGHT)
	# Корни и тень у основания.
	_rect(img, 10, 45, 12, 2, Color(0.07, 0.12, 0.09, 0.55))
	_px(img, 11, 43, C_WOOD_DARK)
	_px(img, 20, 43, C_WOOD_DARK)
	return img

func _sprite_rock() -> Image:
	var img := _new_image(24, 16)
	_rect(img, 3, 13, 18, 2, Color(0.07, 0.1, 0.09, 0.5))
	_disc(img, 12, 10, 7, C_OUTLINE)
	_disc(img, 12, 10, 6, C_STONE)
	_disc(img, 9, 7, 3, Color("a4acb6"))
	_rect(img, 5, 12, 14, 3, C_STONE_SHADE)
	_line(img, 10, 6, 15, 9, C_STONE_SHADE)
	return img

func _sprite_fence() -> Image:
	var img := _new_image(16, 16)
	_rect(img, 2, 3, 3, 12, C_OUTLINE)
	_rect(img, 3, 4, 1, 10, C_WOOD)
	_rect(img, 11, 3, 3, 12, C_OUTLINE)
	_rect(img, 12, 4, 1, 10, C_WOOD)
	_rect(img, 0, 5, 16, 3, C_OUTLINE)
	_rect(img, 0, 6, 16, 1, C_WOOD)
	_rect(img, 0, 10, 16, 3, C_OUTLINE)
	_rect(img, 0, 11, 16, 1, C_WOOD)
	_rect(img, 4, 6, 2, 1, C_WOOD_LIGHT)
	_rect(img, 6, 11, 2, 1, C_WOOD_LIGHT)
	return img

func _sprite_campfire() -> Image:
	var img := _new_image(16, 16)
	_rect(img, 3, 13, 10, 2, Color(0.1, 0.08, 0.06, 0.5))
	# Каменное кольцо.
	for x in [2, 6, 10, 13]:
		_rect(img, x, 12, 2, 2, C_STONE_SHADE)
	_rect(img, 3, 11, 2, 1, C_STONE)
	_rect(img, 11, 11, 2, 1, C_STONE)
	# Поленья.
	_line(img, 4, 12, 11, 9, C_WOOD_DARK, 2)
	_line(img, 11, 12, 4, 9, C_WOOD_DARK, 2)
	# Пламя.
	_disc(img, 8, 7, 4, C_FLAME_OUT)
	_disc(img, 8, 6, 3, C_FLAME_MID)
	_disc(img, 8, 7, 2, C_FLAME_CORE)
	_px(img, 8, 1, C_FLAME_OUT)
	_px(img, 6, 3, C_FLAME_MID)
	_px(img, 10, 2, C_FLAME_MID)
	_px(img, 8, 2, C_FLAME_CORE)
	return img

func _sprite_tent() -> Image:
	var img := _new_image(48, 40)
	_rect(img, 4, 37, 40, 3, Color(0.07, 0.1, 0.09, 0.45))
	# Треугольный шатёр.
	for y in range(0, 34):
		var half := int(round(float(y) * 20.0 / 34.0))
		_line(img, 24 - half, 4 + y, 24 + half, 4 + y, C_CANVAS_SHADE if y < 2 else C_CANVAS)
		_px(img, 24 - half, 4 + y, C_OUTLINE)
		_px(img, 24 + half, 4 + y, C_OUTLINE)
	_line(img, 4, 38, 24, 4, C_OUTLINE)
	_line(img, 44, 38, 24, 4, C_OUTLINE)
	_line(img, 4, 38, 44, 38, C_OUTLINE)
	# Полоса-узор и вход.
	for y in range(6, 34):
		var half := int(round(float(y - 4) * 20.0 / 34.0))
		if half > 4:
			_line(img, 24 - half + 3, 4 + y, 24 - half + 5, 4 + y, C_TENT_RED)
	for y in range(16, 38):
		var half := int(round(float(y - 16) * 7.0 / 22.0))
		_line(img, 24 - half, 4 + y, 24 + half, 4 + y, C_WOOD_DARK)
	# Флажок на вершине.
	_rect(img, 24, 0, 1, 4, C_WOOD_DARK)
	_rect(img, 25, 0, 4, 3, C_TENT_RED)
	return img

func _sprite_gate() -> Image:
	var img := _new_image(64, 64)
	# Ступени.
	_rect(img, 2, 56, 60, 8, C_GATE_DARK)
	_rect(img, 6, 54, 52, 4, C_GATE_STONE)
	_rect(img, 10, 52, 44, 4, C_GATE_STONE)
	# Пилоны.
	_rect(img, 8, 12, 14, 42, C_GATE_DARK)
	_rect(img, 10, 12, 10, 42, C_GATE_STONE)
	_rect(img, 42, 12, 14, 42, C_GATE_DARK)
	_rect(img, 44, 12, 10, 42, C_GATE_STONE)
	# Арка.
	_rect(img, 8, 4, 48, 12, C_GATE_DARK)
	_rect(img, 12, 6, 40, 8, C_GATE_STONE)
	for i in range(8):
		var half := 22 - i * 2
		_line(img, 32 - half, 16 + i, 32 + half, 16 + i, C_GATE_DARK if i < 2 else C_GATE_VOID)
	# Тёмный проём с рунами.
	_rect(img, 22, 24, 20, 30, C_GATE_VOID)
	_rect(img, 24, 26, 2, 26, C_GATE_DARK)
	_rect(img, 38, 26, 2, 26, C_GATE_DARK)
	for yy in range(28, 48, 6):
		_px(img, 32, yy, C_RUNE)
		_px(img, 31, yy + 1, C_RUNE)
		_px(img, 33, yy + 1, C_RUNE)
		_px(img, 32, yy + 2, C_RUNE)
	_px(img, 30, 8, C_RUNE)
	_px(img, 31, 7, C_RUNE)
	_px(img, 32, 8, C_RUNE)
	_px(img, 33, 7, C_RUNE)
	_px(img, 34, 8, C_RUNE)
	# Блик на камне.
	_rect(img, 12, 14, 1, 22, C_STONE_SHADE)
	_rect(img, 46, 14, 1, 22, C_STONE_SHADE)
	return img

func _sprite_notice_board() -> Image:
	var img := _new_image(24, 24)
	_rect(img, 3, 21, 18, 2, Color(0.07, 0.1, 0.08, 0.45))
	_rect(img, 5, 8, 2, 14, C_OUTLINE)
	_rect(img, 6, 9, 1, 12, C_WOOD_DARK)
	_rect(img, 17, 8, 2, 14, C_OUTLINE)
	_rect(img, 18, 9, 1, 12, C_WOOD_DARK)
	_rect(img, 3, 3, 18, 12, C_OUTLINE)
	_rect(img, 4, 4, 16, 10, C_WOOD)
	_rect(img, 5, 5, 6, 6, C_PAPER)
	_rect(img, 12, 5, 7, 4, C_PAPER)
	_rect(img, 12, 10, 7, 3, C_FLOWER_Y)
	for i in range(3):
		_line(img, 6, 7 + i * 2, 10, 7 + i * 2, C_STONE_SHADE)
	# Крыша-козырёк.
	_rect(img, 2, 1, 20, 3, C_TENT_RED)
	_rect(img, 2, 3, 20, 1, C_OUTLINE)
	return img

func _sprite_signpost() -> Image:
	var img := _new_image(16, 24)
	_rect(img, 4, 22, 8, 2, Color(0.07, 0.1, 0.08, 0.45))
	_rect(img, 7, 8, 3, 15, C_OUTLINE)
	_rect(img, 8, 9, 1, 13, C_WOOD_DARK)
	_rect(img, 1, 3, 14, 8, C_OUTLINE)
	_rect(img, 2, 4, 12, 6, C_WOOD)
	_rect(img, 14, 6, 2, 2, C_WOOD)
	_rect(img, 13, 5, 1, 1, C_WOOD)
	_rect(img, 13, 8, 1, 1, C_WOOD)
	_line(img, 4, 6, 11, 6, C_WOOD_LIGHT)
	_line(img, 4, 8, 9, 8, C_WOOD_LIGHT)
	return img

func _sprite_chest() -> Image:
	var img := _new_image(16, 16)
	_rect(img, 2, 14, 12, 2, Color(0.07, 0.1, 0.08, 0.45))
	_rect(img, 2, 4, 12, 10, C_OUTLINE)
	_rect(img, 3, 5, 10, 8, C_WOOD)
	_rect(img, 3, 5, 10, 3, C_WOOD_DARK)
	_rect(img, 3, 5, 10, 1, C_GOLD)
	_rect(img, 7, 7, 2, 3, C_GOLD)
	_px(img, 8, 8, C_OUTLINE)
	_rect(img, 3, 12, 10, 1, C_WOOD_DARK)
	_px(img, 4, 6, C_WOOD_LIGHT)
	_px(img, 11, 6, C_WOOD_LIGHT)
	return img

func _sprite_gatekeeper() -> Image:
	var img := _new_image(24, 32)
	_rect(img, 5, 29, 14, 3, Color(0.07, 0.1, 0.09, 0.45))
	# Плащ.
	_rect(img, 6, 14, 12, 15, C_OUTLINE)
	_rect(img, 7, 15, 10, 13, C_CLOAK)
	_rect(img, 7, 15, 3, 13, C_CLOAK_DARK)
	_rect(img, 15, 16, 2, 12, C_CLOAK_DARK)
	# Капюшон и лицо.
	_rect(img, 7, 4, 10, 11, C_OUTLINE)
	_rect(img, 8, 5, 8, 10, C_CLOAK)
	_rect(img, 10, 8, 5, 6, C_SKIN)
	_px(img, 11, 10, C_OUTLINE)
	_px(img, 14, 10, C_OUTLINE)
	_rect(img, 10, 12, 5, 2, C_STONE_SHADE)
	# Пояс и фонарь.
	_rect(img, 7, 22, 10, 2, C_WOOD_DARK)
	_rect(img, 15, 23, 2, 2, C_GOLD)
	# Посох.
	_rect(img, 19, 6, 2, 24, C_OUTLINE)
	_rect(img, 20, 7, 1, 22, C_WOOD)
	_disc(img, 20, 5, 2, C_GOLD)
	_px(img, 20, 5, C_FLAME_CORE)
	# Ноги.
	_rect(img, 8, 28, 3, 2, C_CANVAS_SHADE)
	_rect(img, 13, 28, 3, 2, C_CANVAS_SHADE)
	return img
